#######################################################################
function Test-Modules {
    <#
    .SYNOPSIS
        Checks if the PSSQLite and PSWriteColor modules are installed and prompts the user to install it if it is not.
    #>
    try {
        if (-not (Get-Module -ListAvailable -Name PSSQLite)) {
            Write-Host "Warning: The PSSQLite module is not installed. This module is required for SQLite database operations." -ForegroundColor Yellow
            $install = Read-Host "Do you want to install it now? (y/n)"
            if ($install -eq 'y') {
                Write-Host "Installing PSSQLite module..." -ForegroundColor Blue
                Install-Module -Name "PSSQLite" -Force
                Write-Host "PSSQLite module installed successfully." -ForegroundColor Green
            }
            else {
                Write-Host "Error: PSSQLite module not installed. Aborting script." -ForegroundColor Red
                throw "PSSQLite module not installed."
            }
        }
        Import-Module PSSQLite
#######################################################################
        if (-not (Get-Module -ListAvailable -Name PSWriteColor)) {
            Write-Host "Warning: The PSWriteColor module is not installed. This module is required for SQLite database operations." -ForegroundColor Yellow
            $install = Read-Host "Do you want to install it now? (y/n)"
            if ($install -eq 'y') {
                Write-Host "Installing PSWriteColor module..." -ForegroundColor Blue
                Install-Module -Name "PSWriteColor" -Force
                Write-Host "PSWriteColor module installed successfully." -ForegroundColor Green
            }
            else {
                Write-Host "Error: PSWriteColor module not installed. Aborting script." -ForegroundColor Red
                throw "PSWriteColor module not installed."
            }
        }
        Import-Module PSWriteColor
    }
    catch {
        throw "An error occurred during PSSQLite/PSWriteColor module check or installation: $($_.Exception.Message)"
    }
}
#######################################################################
function Invoke-GalleryDLProcess {
    <#
    .SYNOPSIS
        Runs gallery-dl while streaming its output to the console and capturing it,
        so that the result can be classified by exit code and log messages.
    #>
    param (
        [string]$FilePath,
        [string[]]$ArgumentList
    )

    $lines = [System.Collections.Generic.List[string]]::new()
    & $FilePath @ArgumentList 2>&1 | ForEach-Object {
        $text = $_.ToString()
        $lines.Add($text)
        Write-Host $text
    }

    [pscustomobject]@{
        ExitCode = $LASTEXITCODE
        Output   = ($lines -join "`n")
    }
}
#######################################################################
function Get-GalleryDLResult {
    <#
    .SYNOPSIS
        Classifies a gallery-dl run by exit code and output text.
        Exit code 4 covers 404/not-found galleries as well as other HTTP
        failures, and quota-limit aborts can be reported as exit code 1,
        so the output text has to be checked to tell them apart.
    .RETURNVALUE
        'success' | 'quota_limit' | 'not_found' | 'download_error' |
        'auth_error' | 'challenge' | 'http_error' | 'other'
    #>
    param (
        [int]$ExitCode,
        [string]$Output
    )

    if ($ExitCode -eq 0) {
        return 'success'
    }

    switch ($ExitCode) {
        8   { return 'challenge' }
        16  { return 'auth_error' }
        32  { return 'input_error' }
        128 { return 'os_error' }
    }

    # Current gallery-dl versions report quota-limit aborts as a general error
    # (exit code 1), while older versions/sites may use exit code 4.
    if ($Output -match 'image limit exceeded|reached the image limit|image limit reached|not enough gp|insufficient gp|quota exceeded') {
        return 'quota_limit'
    }

    if ($ExitCode -eq 4) {
        if ($Output -match 'NotFoundError|could not be found') {
            return 'not_found'
        }
        if ($Output -match 'failed to download|DownloadError') {
            return 'download_error'
        }
        return 'http_error'
    }

    return 'other'
}
#######################################################################
function Invoke-GalleryDLCommand {
    <#
    .SYNOPSIS
        Runs a pre-built gallery-dl command string while streaming its output to
        the console and capturing it, so the result can be classified by exit
        code and log messages.
    #>
    param (
        [string]$Command
    )

    $lines = [System.Collections.Generic.List[string]]::new()
    Invoke-Expression -Command "$Command 2>&1" | ForEach-Object {
        $text = $_.ToString()
        $lines.Add($text)
        Write-Host $text
    }

    [pscustomobject]@{
        ExitCode = $LASTEXITCODE
        Output   = ($lines -join "`n")
    }
}
#######################################################################
function Initialize-QuotaLimitTable {
    <#
    .SYNOPSIS
        Ensures the ExHentai Data table exists with the current schema (an id
        PRIMARY KEY that constrains the table to a single row) and migrates
        legacy tables that lack the id column.
    #>
    param (
        [string]$DatabasePath
    )

    $columns = Invoke-SqliteQuery -DataSource $DatabasePath -Query "PRAGMA table_info(Data);"

    if (-not $columns) {
        $createQuery = "CREATE TABLE Data (id INTEGER PRIMARY KEY CHECK (id = 1), last_quota_limit_date TEXT);"
        Invoke-SqliteQuery -DataSource $DatabasePath -Query $createQuery
    } elseif (@($columns | ForEach-Object { $_.name }) -notcontains 'id') {
        $migrateQuery = @"
DROP TABLE IF EXISTS Data_old;
ALTER TABLE Data RENAME TO Data_old;
CREATE TABLE Data (id INTEGER PRIMARY KEY CHECK (id = 1), last_quota_limit_date TEXT);
INSERT INTO Data (id, last_quota_limit_date) SELECT 1, MAX(last_quota_limit_date) FROM Data_old;
DROP TABLE Data_old;
"@
        Invoke-SqliteQuery -DataSource $DatabasePath -Query $migrateQuery
    }
}
#######################################################################
function Set-QuotaLimitDate {
    <#
    .SYNOPSIS
        Records the current time as the moment an ExHentai image quota limit was hit.
    #>
    param (
        [string]$DatabasePath
    )

    Initialize-QuotaLimitTable -DatabasePath $DatabasePath

    $now = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    $updateQuery = "INSERT OR REPLACE INTO Data (id, last_quota_limit_date) VALUES (1, '$now');"
    Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
    return $now
}
#######################################################################
function Get-QuotaLimitDate {
    <#
    .SYNOPSIS
        Returns the last recorded quota-limit timestamp, or $null if none is stored.
    #>
    param (
        [string]$DatabasePath
    )

    Initialize-QuotaLimitTable -DatabasePath $DatabasePath

    $query = "SELECT last_quota_limit_date FROM Data WHERE id = 1;"
    $result = Invoke-SqliteQuery -DataSource $DatabasePath -Query $query
    return $result.last_quota_limit_date
}
#######################################################################
function Test-QuotaCooldown {
    <#
    .SYNOPSIS
        Checks whether a quota cooldown is currently active, i.e. the last recorded
        quota-limit hit happened less than $CooldownSeconds ago.
    .RETURNVALUE
        $true if a cooldown is active, $false otherwise.
    #>
    param (
        [string]$DatabasePath,
        [int]$CooldownSeconds
    )

    $lastQuotaDate = Get-QuotaLimitDate -DatabasePath $DatabasePath
    if (-not $lastQuotaDate) {
        return $false
    }

    $lastQuota = [datetime]::ParseExact($lastQuotaDate, "yyyy-MM-dd HH:mm:ss", $null)
    $elapsed = (New-TimeSpan -Start $lastQuota -End (Get-Date)).TotalSeconds
    return ($elapsed -lt $CooldownSeconds)
}
#######################################################################
function Create-Database-If-It-Doesnt-Exist {
    param (
        [string]$DatabasePath,
        [string]$Site
    )
#######################################################################
	if (-not (Test-Path -Path $DatabasePath)) {
		if ($Site -eq "Hitomi") {
			$createUrlTableQuery = "CREATE TABLE IF NOT EXISTS URL (url TEXT PRIMARY KEY, last_fetch_date TEXT);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createUrlTableQuery
		
			$createTableQuery = "CREATE TABLE IF NOT EXISTS Galleries (
				gallery_id INTEGER PRIMARY KEY,
				title TEXT,
				title_jpn TEXT,
				gallery_type TEXT,
				language TEXT,
				lang TEXT,
				post_date TEXT,
				group_name TEXT,
				artists TEXT,
				parody TEXT,
				characters TEXT,
				tags TEXT,
				page_count INTEGER,
				label TEXT,
				downloaded INTEGER DEFAULT 0 CHECK (downloaded IN (0,1)),
				favorite INTEGER DEFAULT 0 CHECK (favorite IN (0,1)),
				deleted INTEGER DEFAULT 0 CHECK (deleted IN (0,1)),
				duplicate_or_language_preference INTEGER DEFAULT 0 CHECK (duplicate_or_language_preference IN (0,1))
			);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createTableQuery
			Write-Host "Database created at: $DatabasePath" -ForegroundColor Green
#######################################################################
		} elseif ($Site -eq "Pixiv") {
			# Ensure Usernames table exists
			$createUrlTableQuery = "CREATE TABLE IF NOT EXISTS Usernames (user_id INTEGER PRIMARY KEY, username TEXT NOT NULL, profile_image TEXT, last_fetch_date TEXT, deleted INTEGER DEFAULT 0 CHECK (deleted IN (0,1)));"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createUrlTableQuery
		
			# Ensure Posts table exists
			$createTableQuery = "CREATE TABLE IF NOT EXISTS Posts (
				post_id INTEGER PRIMARY KEY,
				title TEXT,
				type TEXT,
				user_name TEXT,
				user_id INTEGER,
				post_date TEXT,
				caption TEXT,
				tags TEXT,
				page_count INTEGER,
				sanity_level INTEGER,
				illust_ai_type INTEGER,
				illust_book_style INTEGER,
				rating TEXT,
				downloaded INTEGER DEFAULT 0 CHECK (downloaded IN (0,1)),
				favorite INTEGER DEFAULT 0 CHECK (favorite IN (0,1)),
				deleted INTEGER DEFAULT 0 CHECK (deleted IN (0,1))
			);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createTableQuery
			Write-Host "Database created at: $DatabasePath" -ForegroundColor Green
#######################################################################
		} elseif ($Site -eq "ExHentai") {
			$createUrlTableQuery = "CREATE TABLE IF NOT EXISTS Data (id INTEGER PRIMARY KEY CHECK (id = 1), last_quota_limit_date TEXT);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createUrlTableQuery
			
			$createUrlTableQuery = "CREATE TABLE IF NOT EXISTS URL (url TEXT PRIMARY KEY, last_fetch_date TEXT);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createUrlTableQuery
		
			$createTableQuery = "CREATE TABLE IF NOT EXISTS Galleries (
				gallery_id INTEGER PRIMARY KEY,
				token TEXT,
				title TEXT,
				title_jpn TEXT,
				eh_category TEXT,
				uploader TEXT,
				group_name TEXT,
				artists TEXT,
				parody TEXT,
				characters TEXT,
				post_date TEXT,
				language TEXT,
				lang TEXT,
				filesize INTEGER,
				filecount INTEGER,
				tags TEXT,
				ai_generated INTEGER DEFAULT 0 CHECK (ai_generated IN (0,1)),
				label TEXT,
				downloaded INTEGER DEFAULT 0 CHECK (downloaded IN (0,1)),
				favorite INTEGER DEFAULT 0 CHECK (favorite IN (0,1)),
				deleted INTEGER DEFAULT 0 CHECK (deleted IN (0,1)),
				duplicate_or_language_preference INTEGER DEFAULT 0 CHECK (duplicate_or_language_preference IN (0,1))
			);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createTableQuery
			Write-Host "Database created at: $DatabasePath" -ForegroundColor Green
#######################################################################
		} elseif ($Site -eq "HentaiEnvy") {
			$createUrlTableQuery = "CREATE TABLE IF NOT EXISTS URL (
			url TEXT PRIMARY KEY, 
			last_fetch_date TEXT,
			last_gallery_id INTEGER
			);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createUrlTableQuery
		
			$createTableQuery = "CREATE TABLE IF NOT EXISTS Galleries (
				gallery_id INTEGER PRIMARY KEY,
				title TEXT,
				title_alt TEXT,
				gallery_type TEXT,
				group_name TEXT,
				artists TEXT,
				parody TEXT,
				characters TEXT,
				language TEXT,
				lang TEXT,
				filecount INTEGER,
				tags TEXT,
				label TEXT,
				downloaded INTEGER DEFAULT 0 CHECK (downloaded IN (0,1)),
				favorite INTEGER DEFAULT 0 CHECK (favorite IN (0,1)),
				deleted INTEGER DEFAULT 0 CHECK (deleted IN (0,1)),
				duplicate_or_language_preference INTEGER DEFAULT 0 CHECK (duplicate_or_language_preference IN (0,1))
			);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createTableQuery
			Write-Host "Database created at: $DatabasePath" -ForegroundColor Green
#######################################################################
		} elseif ($Site -eq "Desuarchive") {
			$createUrlTableQuery = "CREATE TABLE IF NOT EXISTS URL (url TEXT PRIMARY KEY, last_fetch_date TEXT);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createUrlTableQuery

			$createTableQuery = "CREATE TABLE IF NOT EXISTS Posts (
				num INTEGER PRIMARY KEY,
				thread_num INTEGER,
				op INTEGER,
				timestamp INTEGER,
				post_date TEXT,
				capcode TEXT,
				name TEXT,
				trip TEXT,
				title TEXT,
				comment TEXT,
				board TEXT,
				media_filename TEXT,
				media_w INTEGER,
				media_h INTEGER,
				media_size INTEGER,
				media_hash TEXT,
				label TEXT,
				downloaded INTEGER DEFAULT 0 CHECK (downloaded IN (0,1)),
				favorite INTEGER DEFAULT 0 CHECK (favorite IN (0,1)),
				deleted INTEGER DEFAULT 0 CHECK (deleted IN (0,1))
			);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createTableQuery
			Write-Host "Database created at: $DatabasePath" -ForegroundColor Green
#######################################################################
		} elseif ($Site -eq "Reddit") {
			$createUrlTableQuery = "CREATE TABLE IF NOT EXISTS URL (url TEXT PRIMARY KEY, last_fetch_date TEXT);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createUrlTableQuery

			$createTableQuery = "CREATE TABLE IF NOT EXISTS Posts (
				id TEXT PRIMARY KEY,
				name TEXT,
				author TEXT,
				subreddit TEXT,
				title TEXT,
				ups INTEGER,
				num_comments INTEGER,
				created_utc INTEGER,
				post_date TEXT,
				over_18 INTEGER DEFAULT 0 CHECK (over_18 IN (0,1)),
				label TEXT,
				downloaded INTEGER DEFAULT 0 CHECK (downloaded IN (0,1)),
				favorite INTEGER DEFAULT 0 CHECK (favorite IN (0,1)),
				deleted INTEGER DEFAULT 0 CHECK (deleted IN (0,1))
			);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createTableQuery
			Write-Host "Database created at: $DatabasePath" -ForegroundColor Green
		}
	}
}
#######################################################################
function Resolve-Directory-Name {
    param(
        [string]$SiteName,
        [psobject]$SQLObject
    )
	
	$psResolvedDirectory = $DirectoryVariable
	
	$invalidPathChars = [System.IO.Path]::GetInvalidPathChars()
	$invalidFileNameChars = [System.IO.Path]::GetInvalidFileNameChars()
	$allInvalidChars = ($invalidPathChars + $invalidFileNameChars | Where-Object { $_ -ne '/' -and $_ -ne '\' } | Select-Object -Unique) -join ''
	$regex = "[$([regex]::Escape($allInvalidChars))]"
	
	if ($SiteName -in @("Hitomi", "Exhentai", "HentaiEnvy")) {
		$groupOrArtistValue = if (-not [string]::IsNullOrWhiteSpace($SQLObject.group_name)) { 
			$SQLObject.group_name
		} else {
			$artistList = ($SQLObject.artists -split ',') | ForEach-Object { $_.Trim() }
			$limitedArtists = $artistList | Select-Object -First $MaxArtistNames
			($limitedArtists -join ', ').Trim()
		}
		$groupOrArtistValue = $groupOrArtistValue -replace '[\\/]', ' '
		$psResolvedDirectory = $psResolvedDirectory -replace '%Group_else_Artist%', $groupOrArtistValue
	}
##########################################################################
	foreach ($prop in $SQLObject.PSObject.Properties) {
		if ($prop.Name -eq 'post_date') {
			$match = [regex]::Match($psResolvedDirectory, '%(post_)?date_([^%]+)%')
			if ($match.Success) {
				$dateFormat = $match.Groups[2].Value
				$formattedDate = (Get-Date $SQLObject.post_date).ToString($dateFormat)
				$psResolvedDirectory = $psResolvedDirectory -replace $match.Value, $formattedDate
				
				$unixTimestamp = [long]([datetime]::Parse($SQLObject.post_date).Subtract((Get-Date "1970-01-01")).TotalSeconds)
				$psResolvedDirectory = $psResolvedDirectory -replace '%unix_timestamp%', $unixTimestamp
			}
		} elseif ($prop.Name -eq 'title') {
			$placeholder = "%title%" # truncate title to max length 
			$truncatedTitle = if ($prop.Value.Length -gt $MaxTitleCharacters) {
				$prop.Value.Substring(0, $MaxTitleCharacters) 
			} else { 
				$prop.Value 
			}
			$truncatedTitle = $truncatedTitle -replace '[\\/]', ' ' #remove /\
			$psResolvedDirectory = $psResolvedDirectory -replace $placeholder, $truncatedTitle 	
			
		} elseif ($prop.Name -eq 'artists') {
			$placeholder = "%artists%"
			# Split artists by comma into an array
			$artistList = ($prop.Value -split ',') | ForEach-Object { $_.Trim() }
			# Limit to max number of artists (e.g. 3)
			$limitedArtists = $artistList | Select-Object -First $MaxArtistNames
			# Join them back into a string
			$truncatedArtists = ($limitedArtists -join ',').Trim()
			# Remove slashes
			$truncatedArtists = $truncatedArtists -replace '[\\/]', ' '
			$psResolvedDirectory = $psResolvedDirectory -replace $placeholder, $truncatedArtists

		} else {
			$placeholder = "%$($prop.Name)%"
			$psResolvedDirectory = $psResolvedDirectory -replace $placeholder, $prop.Value
		}
	}
#######################################################################
	$psResolvedDirectory = $psResolvedDirectory -replace $regex, ''
					
    return $psResolvedDirectory
}
#######################################################################
function Resolve-Filename {
    param(
        [string]$SiteName,
        [psobject]$SQLObject
    )

	$baseFilename = $FilenameVariable
	
	$invalidPathChars = [System.IO.Path]::GetInvalidPathChars()
	$invalidFileNameChars = [System.IO.Path]::GetInvalidFileNameChars()
	$allInvalidChars = ($invalidPathChars + $invalidFileNameChars | Where-Object { $_ -ne '/' -and $_ -ne '\' } | Select-Object -Unique) -join ''
	$regex = "[$([regex]::Escape($allInvalidChars))]"
	
	if ($SiteName -in @("Hitomi", "Exhentai", "HentaiEnvy")) {
		$groupOrArtistValue = if (-not [string]::IsNullOrWhiteSpace($SQLObject.group_name)) { 
			$SQLObject.group_name 
		} else {
			$artistList = ($SQLObject.artists -split ',') | ForEach-Object { $_.Trim() }
			$limitedArtists = $artistList | Select-Object -First $MaxArtistNames
			($limitedArtists -join ', ').Trim()
		}
		$groupOrArtistValue = $groupOrArtistValue -replace '[\\/]', ' '
		$baseFilename = $baseFilename -replace '%Group_else_Artist%', $groupOrArtistValue
	}
#######################################################################
	foreach ($prop in $SQLObject.PSObject.Properties) {
		if ($prop.Name -eq 'post_date') {
			$match = [regex]::Match($baseFilename, '%(post_)?date_([^%]+)%')
			if ($match.Success) {
				$dateFormat = $match.Groups[2].Value
				$formattedDate = (Get-Date $SQLObject.post_date).ToString($dateFormat)
				$baseFilename = $baseFilename -replace $match.Value, $formattedDate
				
				$unixTimestamp = [long]([datetime]::Parse($SQLObject.post_date).Subtract((Get-Date "1970-01-01")).TotalSeconds)
				$baseFilename = $baseFilename -replace '%unix_timestamp%', $unixTimestamp
			}
			
		} elseif ($prop.Name -eq 'title') {
			$placeholder = "%title%"
			$truncatedTitle = if ($prop.Value.Length -gt $MaxTitleCharacters) { 
				$prop.Value.Substring(0, $MaxTitleCharacters) 
			} else { 
				$prop.Value 
			} 
			$truncatedTitle = $truncatedTitle -replace '[\\/]', ' ' #remove /\
			$baseFilename = $baseFilename -replace $placeholder, $truncatedTitle
			
		} elseif ($prop.Name -eq 'artists') {
			$placeholder = "%artists%"
			# Split artists by comma into an array
			$artistList = ($prop.Value -split ',') | ForEach-Object { $_.Trim() }
			# Limit to max number of artists (e.g. 3)
			$limitedArtists = $artistList | Select-Object -First $MaxArtistNames
			# Join them back into a string
			$truncatedArtists = ($limitedArtists -join ',').Trim()
			# Remove slashes
			$truncatedArtists = $truncatedArtists -replace '[\\/]', ' '
			$baseFilename = $baseFilename -replace $placeholder, $truncatedArtists
			
		} elseif ($prop.Name -ne 'page_count' -and $prop.Name -ne 'num') {
			$placeholder = "%$($prop.Name)%"
			$baseFilename = $baseFilename -replace $placeholder, $prop.Value
		}
	}
#######################################################################
	#remove invalid characters
	$baseFilename = $baseFilename -replace $regex, ''
	
	# This is mainly for numbering placeholders that gallery-dl must handle
	if ($SiteName -eq "Pixiv") {
		$baseFilename = $baseFilename -replace '%num%', '{num:A+1}'	#otherwise it will start at 0 for pixiv
	} else {
		$baseFilename = $baseFilename -replace '%num%', '{num}'
	}
	
	if ($SiteName -in @("Hitomi", "Pixiv")) {
		$baseFilename = $baseFilename -replace '%page_count%', $SQLObject.page_count
	} elseif ($SiteName -in @("ExHentai", "HentaiEnvy")) {
		$baseFilename = $baseFilename -replace '%filecount%', $SQLObject.filecount
	}
	
	$baseFilename = $baseFilename -replace '%extension%', '{extension}'	
#######################################################################
    return $baseFilename
}
#######################################################################
function Resolve-Metadata-Filename {
    param(
        [string]$SiteName,
        [psobject]$SQLObject
    )
	
	$metadataFilename = $MetadataFilenameVariable
	
	$invalidPathChars = [System.IO.Path]::GetInvalidPathChars()
	$invalidFileNameChars = [System.IO.Path]::GetInvalidFileNameChars()
	$allInvalidChars = ($invalidPathChars + $invalidFileNameChars | Where-Object { $_ -ne '/' -and $_ -ne '\' } | Select-Object -Unique) -join ''
	$regex = "[$([regex]::Escape($allInvalidChars))]"
	
	if ($SiteName -in @("Hitomi", "Exhentai", "HentaiEnvy")) {
		$groupOrArtistValue = if (-not [string]::IsNullOrWhiteSpace($SQLObject.group_name)) { 
			$SQLObject.group_name 
		} else {
			$artistList = ($SQLObject.artists -split ',') | ForEach-Object { $_.Trim() }
			$limitedArtists = $artistList | Select-Object -First $MaxArtistNames
			($limitedArtists -join ', ').Trim()
		}
		$groupOrArtistValue = $groupOrArtistValue -replace '[\\/]', ' '
		$metadataFilename = $metadataFilename -replace '%Group_else_Artist%', $groupOrArtistValue
	}
#######################################################################
	foreach ($prop in $SQLObject.PSObject.Properties) {
		if ($prop.Name -eq 'post_date') {
			$match = [regex]::Match($metadataFilename, '%(post_)?date_([^%]+)%')
			if ($match.Success) {
				$dateFormat = $match.Groups[2].Value
				$formattedDate = (Get-Date $SQLObject.post_date).ToString($dateFormat)
				$metadataFilename = $metadataFilename -replace $match.Value, $formattedDate
				
				$unixTimestamp = [long]([datetime]::Parse($SQLObject.post_date).Subtract((Get-Date "1970-01-01")).TotalSeconds)
				$baseFilename = $baseFilename -replace '%unix_timestamp%', $unixTimestamp
			}
			
		} elseif ($prop.Name -eq 'title') {
			$placeholder = "%title%"
			$truncatedTitle = if ($prop.Value.Length -gt $MaxTitleCharacters) { 
				$prop.Value.Substring(0, $MaxTitleCharacters) 
			} else { 
				$prop.Value 
			} 
			$truncatedTitle = $truncatedTitle -replace '[\\/]', ' ' #remove /\
			$metadataFilename = $metadataFilename -replace $placeholder, $truncatedTitle
			
		} elseif ($prop.Name -eq 'artists') {
			$placeholder = "%artists%"
			# Split artists by comma into an array
			$artistList = ($prop.Value -split ',') | ForEach-Object { $_.Trim() }
			# Limit to max number of artists (e.g. 3)
			$limitedArtists = $artistList | Select-Object -First $MaxArtistNames
			# Join them back into a string
			$truncatedArtists = ($limitedArtists -join ',').Trim()
			# Remove slashes
			$truncatedArtists = $truncatedArtists -replace '[\\/]', ' '
			$metadataFilename = $metadataFilename -replace $placeholder, $truncatedArtists
			
		} else {
			$placeholder = "%$($prop.Name)%"
			$metadataFilename = $metadataFilename -replace $placeholder, $prop.Value
		}
	}
#######################################################################
	if ($SiteName -in @("Hitomi", "Exhentai", "HentaiEnvy")) {
		$metadataFilename = $metadataFilename -replace '%id%', $SQLObject.gallery_id
	} elseif ($SiteName -eq "Pixiv") {
		$metadataFilename = $metadataFilename -replace '%id%', $SQLObject.post_id
	} elseif ($SiteName -eq "Desuarchive") {
		$metadataFilename = $metadataFilename -replace '%id%', $SQLObject.num
	}
#######################################################################
	#remove invalid characters
	$metadataFilename = $metadataFilename -replace $regex, ''
	
	$metadataFilename += ".json"
#######################################################################
    return $metadataFilename
}
#######################################################################
function Resolve-Pixiv-Folder-Name {    
	param(
        [string]$sanitizedDirectoryName,
        [string]$BasePath,
        [psobject]$SQLObject
    )
	
	$invalidPathChars = [System.IO.Path]::GetInvalidPathChars()
	$invalidFileNameChars = [System.IO.Path]::GetInvalidFileNameChars()
	$allInvalidChars = ($invalidPathChars + $invalidFileNameChars | Where-Object { $_ -ne '/' -and $_ -ne '\' } | Select-Object -Unique) -join ''
	$regex = "[$([regex]::Escape($allInvalidChars))]"
	
	$galleryMainFolder = Join-Path -Path $BasePath -ChildPath $sanitizedDirectoryName
	$galleryChapterFolder = if ($TachiyomiCompatibility) {
		# Resolve chapter folder path using PowerShell
		$psResolvedChapterFolder = $TachiyomiChapterFolderVariable
		foreach ($prop in $SQLObject.PSObject.Properties) {
			
			if ($prop.Name -eq 'post_date') {
				$match = [regex]::Match($psResolvedChapterFolder, '%(post_)?date_([^%]+)%')
				if ($match.Success) {
					$dateFormat = $match.Groups[2].Value
					$formattedDate = (Get-Date $SQLObject.post_date).ToString($dateFormat)
					$psResolvedChapterFolder = $psResolvedChapterFolder -replace $match.Value, $formattedDate
					
					$unixTimestamp = [long]([datetime]::Parse($SQLObject.post_date).Subtract((Get-Date "1970-01-01")).TotalSeconds)
					$baseFilename = $baseFilename -replace '%unix_timestamp%', $unixTimestamp
				}
				
			} elseif ($prop.Name -eq 'title') {
				$placeholder = "%title%" # truncate title to max length 
				$truncatedTitle = if ($prop.Value.Length -gt $MaxTitleCharacters) { 
					$prop.Value.Substring(0, $MaxTitleCharacters) 
				} else { 
					$prop.Value 
				} 
				$truncatedTitle = $truncatedTitle -replace '[\\/]', ' ' #remove /\
				$psResolvedChapterFolder = $psResolvedChapterFolder -replace $placeholder, $truncatedTitle

			} else {
				$placeholder = "%$($prop.Name)%"
				$psResolvedChapterFolder = $psResolvedChapterFolder -replace $placeholder, $prop.Value
				if ($prop.Name -eq 'post_id') {
					$psResolvedChapterFolder = $psResolvedChapterFolder -replace '%post_id%', $prop.Value
				}
			}
		}
	
		$sanitizedChapterFolderName = $psResolvedChapterFolder -replace $regex, ''
		$sanitizedChapterFolderName = $sanitizedChapterFolderName -replace '[\\/]', ' ' #remove /\
		Join-Path -Path $galleryMainFolder -ChildPath $sanitizedChapterFolderName
	} else { 
		$galleryMainFolder
	}
					
    return $galleryChapterFolder
}
#######################################################################
function Rename-Items {
	param(
        [string]$SiteName
    )
    try {
        $stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()

        if (-not $RenameDirectories) {
            Write-Host "Warning: No rename directories specified in config.ps1. Skipping rename operation." -ForegroundColor Yellow
            return
        }
##########################################################################
        foreach ($renameDir in $RenameDirectories) {
			if (-not (Test-Path -Path $renameDir)) {
				New-Item -Path $renameDir -ItemType Directory -Force | Out-Null
				Write-Host "Directory was empty." -ForegroundColor Red
				return
			} else {
				Write-Host "Scanning directory for renaming: $renameDir" -ForegroundColor Blue
				$infoFiles = Get-ChildItem -LiteralPath $renameDir -Filter "*.json" -Recurse | Where-Object { $_.Name -ne "details.json" }
	
				if ($infoFiles.Count -eq 0) {
					Write-Host "No metadata files found in $renameDir" -ForegroundColor Yellow
					continue
				}
##########################################################################
				$galleryData = @{}
				foreach($infoFile in $infoFiles) {
					$contentFolder = $infoFile.Directory
					$galleryFolder = if ($TachiyomiCompatibility -and $contentFolder.Name -eq "Chapter") {
						$contentFolder.Parent
					} else {
						$contentFolder
					}
					if (-not $galleryData.ContainsKey($galleryFolder.FullName)) {
						$galleryData[$galleryFolder.FullName] = @{
							Folder = $galleryFolder
							InfoFile = $infoFile
						}
					}
				}
##########################################################################
				foreach ($item in $galleryData.Values) {
					$folder = $item.Folder
					$infoFile = $item.InfoFile
					try {
						# get json content
						$jsonContent = Get-Content -LiteralPath $infoFile.FullName | ConvertFrom-Json
##########################################################################
						if ($SiteName -eq "Hitomi") {
							$JsonID = $jsonContent.gallery_id
							$SQLQuery = "SELECT * FROM Galleries WHERE gallery_id = $JsonID"
							$IDNotFoundDBMessage = "Warning: Gallery with ID $JsonID not found in the database. Skipping."
							$ProcessingItemMessage = "`nProcessing gallery: "
##########################################################################
						} elseif ($SiteName -eq "Pixiv") {
							$JsonID = $jsonContent.id
							$SQLQuery = "SELECT * FROM Posts WHERE post_id = $JsonID"
							$IDNotFoundDBMessage = "Warning: Post with ID $JsonID not found in the database. Skipping."
							$ProcessingItemMessage = "`nProcessing post: "
##########################################################################
						} elseif ($SiteName -eq "ExHentai") {
							$JsonID = $jsonContent.gid
							$SQLQuery = "SELECT * FROM Galleries WHERE gallery_id = $JsonID"
							$IDNotFoundDBMessage = "Warning: Gallery with ID $JsonID not found in the database. Skipping."
							$ProcessingItemMessage = "`nProcessing gallery:"
##########################################################################
						} elseif ($SiteName -eq "Desuarchive") {
							$JsonID = $jsonContent.num
							$SQLQuery = "SELECT * FROM Posts WHERE num = $JsonID"
							$IDNotFoundDBMessage = "Warning: Post with ID $JsonID not found in the database. Skipping."
							$ProcessingItemMessage = "`nProcessing post: "
##########################################################################
						} else {
							Write-Host "SiteName not found." -ForegroundColor Red
							continue
						}
##########################################################################
						if (-not $JsonID) {
							Write-Host "Warning: .json file in '$($folder.FullName)' does not contain a ID. Skipping." -ForegroundColor Yellow
							continue
						}
						
						$gallery = Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $SQLQuery
						if (-not $gallery) {
							Write-Host "$IDNotFoundDBMessage" -ForegroundColor Yellow
							continue
						}
						Write-Host "$ProcessingItemMessage $($gallery.title)..." -ForegroundColor Blue
##########################################################################
						#region Path and Filename Resolution
						$sanitizedDirectoryName = Resolve-Directory-Name -SiteName $SiteName -SQLObject $gallery
						$baseFilename = Resolve-Filename -SiteName $SiteName -SQLObject $gallery
						$metadataFilename = Resolve-Metadata-Filename -SiteName $SiteName -SQLObject $gallery
						
						#tachiyomi folder
						if ($SiteName -eq "Pixiv") {
							$sanitizedDirectoryName = Resolve-Pixiv-Folder-Name -BasePath $renameDir -sanitizedDirectoryName $sanitizedDirectoryName -SQLObject $gallery
						}
						#endregion
##########################################################################
						# Rename files
						$contentFolder = if ($TachiyomiCompatibility) { Join-Path -Path $folder.FullName -ChildPath "Chapter" } else { $folder.FullName }
						if (! (Test-Path -LiteralPath $contentFolder)) {
							Write-Host "Warning: Content folder '$contentFolder' not found. Skipping file rename." -ForegroundColor Yellow
						} else {
							$filesToRename = Get-ChildItem -LiteralPath $contentFolder -File | Where-Object { $_.Extension -notin @('.xml', '.json') }
							foreach ($file in $filesToRename) {
								$pageNumberMatch = [regex]::Match($file.Name, '(\(\d+ of \d+\))|(-\d{3,})')
								$pageInfo = $pageNumberMatch.Groups[1].Value
								if ([string]::IsNullOrWhiteSpace($pageInfo)) {
									$pageInfo = $pageNumberMatch.Groups[2].Value
								}
	
								if ([string]::IsNullOrWhiteSpace($pageInfo)) {
									Write-Host "Could not extract page number from $($file.Name). Skipping." -ForegroundColor Yellow
									continue
								}
								
								$numOnly = ($pageInfo -replace '[^0-9]',' ').Trim().Split(' ')[0]
	
								$newFilename = $baseFilename
								#since the Resolve-Filename script already does the replacing, it needs to be {}
								if ($SiteName -eq "Pixiv") {
									$newFilename = $newFilename.Replace("{num:A+1}", $numOnly)
								} else {
									$newFilename = $newFilename.Replace("{num}", $numOnly)
								}
								$newFilename = $newFilename.Replace("{extension}", $file.Extension.TrimStart('.'))
								
								$newFilePath = Join-Path -Path $contentFolder -ChildPath $newFilename
								if($file.FullName -ne $newFilePath){
									Rename-Item -LiteralPath $file.FullName -NewName $newFilename -ErrorAction Stop
									Write-Host "Renamed file to $newFilename" -ForegroundColor Green
								}
							}
						}
##########################################################################
						# Rename metadata file
						$newMetadataPath = Join-Path -Path (Split-Path $infoFile.FullName -Parent) -ChildPath $metadataFilename
						if ($infoFile.FullName -ne $newMetadataPath) {
							Rename-Item -LiteralPath $infoFile.FullName -NewName $metadataFilename -ErrorAction Stop
							Write-Host "Renamed metadata file to $metadataFilename" -ForegroundColor Green
						}
##########################################################################
						# Rename/Move main gallery folder
						if ($SiteName -eq "Pixiv") {
							$newGalleryPath = $sanitizedDirectoryName
						} else {
							$newGalleryPath = Join-Path -Path $renameDir -ChildPath $sanitizedDirectoryName
						}
##########################################################################
						if ($folder.FullName -ne $newGalleryPath) {
##########################################################################
							$oldParentFolder = $folder.Parent
							if ($SiteName -eq "Pixiv") {
								$newParentDir = Split-Path -Path $newGalleryPath -Parent
		
								if (-not (Test-Path -LiteralPath $newParentDir)) {
									New-Item -ItemType Directory -Path $newParentDir -Force | Out-Null
								}
								
								# Move details.json if it exists in the source folder
								$detailsJsonPath = Join-Path -Path $folder.FullName -ChildPath "details.json"
								if (Test-Path -LiteralPath $detailsJsonPath) {
									$newDetailsJsonPath = Join-Path -Path $newParentDir -ChildPath "details.json"
									Move-Item -LiteralPath $detailsJsonPath -Destination $newDetailsJsonPath -Force
									Write-Host "Moved details.json to parent folder." -ForegroundColor Green
								}
	
								# Move cover.png if it exists in the source folder
								$coverPngPath = Join-Path -Path $folder.FullName -ChildPath "cover.png"
								if (Test-Path -LiteralPath $coverPngPath) {
									$newCoverPngPath = Join-Path -Path $newParentDir -ChildPath "cover.png"
									Move-Item -LiteralPath $coverPngPath -Destination $newCoverPngPath -Force
									Write-Host "Moved cover.png to parent folder." -ForegroundColor Green
								}
								
								Move-Item -LiteralPath $folder.FullName -Destination $newGalleryPath -Force
								Write-Host "Moved/Renamed directory to $newGalleryPath" -ForegroundColor Green
##########################################################################
							} else {
								$parentDir = Split-Path -Path $newGalleryPath -Parent
								if (-not (Test-Path -LiteralPath $parentDir)) {
									New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
								}
								Move-Item -LiteralPath $folder.FullName -Destination $newGalleryPath -Force
								Write-Host "Moved/Renamed directory to $newGalleryPath" -ForegroundColor Green
							}
##########################################################################
							# Clean up empty parent directories.
							$currentFolder = $oldParentFolder
							while ($currentFolder.Exists -and $currentFolder.FullName.Length -gt $renameDir.Length) {
								if ((Get-ChildItem -LiteralPath $currentFolder.FullName -Force).Count -eq 0) {
									$pathToDelete = $currentFolder.FullName
									$currentFolder = $currentFolder.Parent # Get next parent before deleting
									Write-Host "Deleting empty parent directory: $pathToDelete" -ForegroundColor Yellow
									Remove-Item -LiteralPath $pathToDelete -Force
								} else {
									break # Stop if the directory is not empty
								}
							}
##########################################################################
						}
##########################################################################
					} catch {
						Write-Host "Error: An error occurred while processing folder '$($folder.FullName)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
					}
				}
			}
        }
        $stopwatch_main.Stop()
        Write-Host "Finished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
##########################################################################
    } catch {
        Write-Host "Error: An unexpected error occurred in Rename-HitomiItems (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
#######################################################################
function Convert-BytesToReadableSize {
    param(
        [Parameter(Mandatory=$true)]
        [long]$Bytes
    )

    if ($Bytes -ge 1TB) {
        "{0:N2} TB" -f ($Bytes / 1TB)
    } elseif ($Bytes -ge 1GB) {
        "{0:N2} GB" -f ($Bytes / 1GB)
    } elseif ($Bytes -ge 1MB) {
        "{0:N2} MB" -f ($Bytes / 1MB)
    } elseif ($Bytes -ge 1KB) {
        "{0:N2} KB" -f ($Bytes / 1KB)
    } else {
        "{0:N0} Bytes" -f $Bytes
    }
}
#######################################################################
function Mark-DuplicateGalleries {
	param(
        [string]$SiteName
    )
    <#
    .SYNOPSIS
        Marks duplicate galleries as downloaded based on language preferences and 'decensored' status.
    #>
    try {
        $stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()

        # 1. Get language preferences
        $preferredLanguages = $LanguageChoice.Split(',').Trim()

        # 2. Read all non-deleted, duplicate_or_language_preference = 0 galleries
        $query = "SELECT * FROM Galleries WHERE duplicate_or_language_preference = 0 AND deleted = 0 AND LOWER(artists) NOT LIKE '%osuwaani%'"
        $galleries = Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $query
        Write-Host "`nFound $($galleries.Count) galleries to process." -ForegroundColor Cyan

        # 3. Normalize titles and group
        $galleriesWithNormalizedTitle = $galleries | ForEach-Object {
            $normalizedTitle = $_.title.Trim()
            # Also remove decensored tag for grouping purposes
            $normalizedTitle = $normalizedTitle -replace '\(decensored\)', ''
            $normalizedTitle = $normalizedTitle.Trim()
			
            # Remove Chinese characters (CJK Unified Ideographs: \u4E00-\u9FFF) 
			$normalizedTitle = $normalizedTitle -replace '[\u4E00-\u9FFF]', '' 
			# Remove Korean characters (Hangul syllables: \uAC00-\uD7AF, Jamo: \u1100-\u11FF) 
			$normalizedTitle = $normalizedTitle -replace '[\uAC00-\uD7AF\u1100-\u11FF]', '' 
			# Trim again to clean up spaces 
			$normalizedTitle = $normalizedTitle.Trim()
			
            $_ | Add-Member -MemberType NoteProperty -Name 'NormalizedTitle' -Value $normalizedTitle -Force
			if ($SiteName -in @("Hitomi", "HentaiEnvy")) {
				$_ | Add-Member -MemberType NoteProperty -Name 'CompositeKey' -Value "$($normalizedTitle)::$($_.artist)" -Force
			} elseif ($SiteName -in @("ExHentai")) {
				$_ | Add-Member -MemberType NoteProperty -Name 'CompositeKey' -Value "$($normalizedTitle)::$($_.artists)" -Force
			}
			$_
        }
##########################################################################
        $groupedGalleries = $galleriesWithNormalizedTitle | Group-Object -Property CompositeKey

        $galleriesToUpdate = [System.Collections.Generic.List[object]]::new()

        # 4. Iterate through groups and apply logic
        foreach ($group in $groupedGalleries) {
            if ($group.Count -le 1) { continue } # No duplicates in this group
			
			if (-not $DuplicateSupressOutput) {
				Write-Host "Processing group: $($group.Name)" -ForegroundColor Cyan
			}

            # Sort to find the best one to keep
            $sortedGroup = $group.Group | Sort-Object -Property @{Expression={
                    # Priority 1: Language preference (lower index is better)
                    $langIndex = [array]::IndexOf($preferredLanguages, $_.language)
                    if ($langIndex -eq -1) { 999 } else { $langIndex }
                }; Ascending = $true }, @{Expression={
                    # Priority 2: Decensored (0 is better)
                    if ($_.title -like '*decensored*') { 0 } else { 1 }
                }; Ascending = $true }, @{Expression={
                    # Priority 3: Page count (higher is better)
					if ($SiteName -in @("Hitomi", "HentaiEnvy")) {
						[int]$_.count
					} elseif ($SiteName -in @("ExHentai")) {
						[int]$_.filecount
					}
                }; Descending = $true }, @{Expression={
                    # Priority 4: Tag count (higher is better)
                    ($_.tags -split ',').Count
                }; Descending = $true }, @{Expression={
                    # Priority 5: Newest first
                    [datetime]$_.post_date
                }; Descending = $true }

            $galleryToKeep = $sortedGroup[0]
			
			#check if decensored
			$decensored = if ($galleryToKeep.title -like '*decensored*') { $true } else { $false }
			
			if (-not $DuplicateSupressOutput) {
				if ($SiteName -in @("Hitomi")) {
					Write-Host "  Keeping: $($galleryToKeep.title) (ID: $($galleryToKeep.gallery_id)) (language: $($galleryToKeep.language)) (pages: $($galleryToKeep.count)) (date: $($galleryToKeep.post_date)) (Decensored: $decensored)" -ForegroundColor Green
				} elseif ($SiteName -in @("ExHentai")) {
					Write-Host "  Keeping: $($galleryToKeep.title) (ID: $($galleryToKeep.gallery_id)) (language: $($galleryToKeep.language)) (pages: $($galleryToKeep.filecount)) (date: $($galleryToKeep.post_date)) (Decensored: $decensored)" -ForegroundColor Green
				} elseif ($SiteName -in @("HentaiEnvy")) {
					Write-Host "  Keeping: $($galleryToKeep.title) (ID: $($galleryToKeep.gallery_id)) (language: $($galleryToKeep.language)) (pages: $($galleryToKeep.count)) (Decensored: $decensored)" -ForegroundColor Green
				}
			}

            $duplicates = $sortedGroup | Where-Object { $_.gallery_id -ne $galleryToKeep.gallery_id }
            
            foreach($dup in $duplicates){
				#check if decensored
				$decensored = if ($dup.title -like '*decensored*') { $true } else { $false }
				if (-not $DuplicateSupressOutput) {
					if ($SiteName -in @("Hitomi")) {
						Write-Host "  Marking as duplicate_or_language_preference: $($dup.title) (ID: $($dup.gallery_id)) (language: $($dup.language)) (pages: $($dup.count))  (date: $($dup.post_date)) (Decensored: $decensored)" -ForegroundColor Yellow
					} elseif ($SiteName -in @("ExHentai")) {
						Write-Host "  Marking as duplicate_or_language_preference: $($dup.title) (ID: $($dup.gallery_id)) (language: $($dup.language)) (pages: $($dup.filecount))  (date: $($dup.post_date)) (Decensored: $decensored)" -ForegroundColor Yellow
					} elseif ($SiteName -in @("HentaiEnvy")) {
						Write-Host "  Marking as duplicate_or_language_preference: $($dup.title) (ID: $($dup.gallery_id)) (language: $($dup.language)) (pages: $($dup.count)) (Decensored: $decensored)" -ForegroundColor Yellow
					}
				}
                $galleriesToUpdate.Add($dup.gallery_id)
            }
        }
##########################################################################
        # 5. Update database
        if ($galleriesToUpdate.Count -gt 0) {
            $idsToUpdate = $galleriesToUpdate -join ','
            $updateQuery = "UPDATE Galleries SET duplicate_or_language_preference = 1 WHERE gallery_id IN ($idsToUpdate)"
            
            Write-Host "`nSetting $($galleriesToUpdate.Count) galleries (out of $($galleries.Count)) as duplicate_or_language_preference in the database..." -ForegroundColor Cyan
            Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $updateQuery
            Write-Host "Database update complete." -ForegroundColor Green
        } else {
            Write-Host "No duplicates found that need updating." -ForegroundColor Yellow
        }

        $stopwatch_main.Stop()
        Write-Host "Finished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
##########################################################################
    } catch {
        Write-Host "Error: An unexpected error occurred in Mark-DuplicateGalleries (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
#######################################################################
function Mark-Favorites {
	param(
        [string]$SiteName
    )
    <#
    .SYNOPSIS
        Scans specified directories for galleries and marks them as favorites in the SQLite database.
    #>
    try {
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()
        if (-not $FavoriteDirectories) {
            Write-Host "Warning: No favorite directories specified in config.ps1. Skipping favorite marking." -ForegroundColor Yellow
        } else {
            foreach ($favDir in $FavoriteDirectories) {
                Write-Host "Scanning favorite directory: $favDir" -ForegroundColor Blue
                $infoFiles = Get-ChildItem -Path $favDir -Filter "*.json" -Recurse | Where-Object { $_.Name -ne "details.json" }

                foreach ($file in $infoFiles) {
					$jsonContent = Get-Content -LiteralPath $file.FullName | ConvertFrom-Json
					$galleryId = $null
					if ($SiteName -in @("Hitomi", "HentaiEnvy")) {
						$galleryId = $jsonContent.gallery_id
					} elseif ($SiteName -in @("ExHentai")) {
						$galleryId = $jsonContent.gid
					} elseif ($SiteName -in @("Pixiv")) {
						$galleryId = $jsonContent.id
					} elseif ($SiteName -in @("Desuarchive")) {
						$galleryId = $jsonContent.num
					}
					
					if ($galleryId) {
						if ($SiteName -in @("Hitomi", "HentaiEnvy", "ExHentai")) {
							$checkQuery = "SELECT 1 FROM Galleries WHERE gallery_id = $galleryId"
						} elseif ($SiteName -in @("Pixiv")) {
							$checkQuery = "SELECT 1 FROM Posts WHERE post_id = $galleryId"
						} elseif ($SiteName -in @("Desuarchive")) {
							$checkQuery = "SELECT 1 FROM Posts WHERE num = $galleryId"
						}
						$exists = Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $checkQuery
					
						if ($exists) {
							if ($SiteName -in @("Hitomi", "HentaiEnvy", "ExHentai")) {
								$updateQuery = "UPDATE Galleries SET favorite = 1 WHERE gallery_id = $galleryId"
							} elseif ($SiteName -in @("Pixiv")) {
								$updateQuery = "UPDATE Posts SET favorite = 1 WHERE post_id = $galleryId"
							} elseif ($SiteName -in @("Desuarchive")) {
								$updateQuery = "UPDATE Posts SET favorite = 1 WHERE num = $galleryId"
							}
							Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $updateQuery
							Write-Host "ID $galleryId marked as favorite." -ForegroundColor Green
						} else {
							Write-Host "Warning: ID $galleryId found in favorite directory but not in database. Skipping." -ForegroundColor Yellow
						}
					} else {
						Write-Host "Warning: .json file in '$($file.DirectoryName)' does not contain a ID for $($SiteName). Skipping." -ForegroundColor Yellow
					}
                }
            }
        }
    } catch {
		Write-Host ("Error: An unexpected error occurred in {0} (function {1}, script {2}, line {3}): {4}" -f `
			$_.InvocationInfo.MyCommand.Name,      # Function or command name
			$_.InvocationInfo.FunctionName,        # Function name (if inside a function)
			$_.InvocationInfo.ScriptName,          # Script file name
			$_.InvocationInfo.ScriptLineNumber,    # Line number
			$_.Exception.Message                   # Exception message
		) -ForegroundColor Red
    }
}
#######################################################################
function Stop-Stopwatch-And-Output-Time {
	param (
		[System.Diagnostics.Stopwatch]$Stopwatch,
		[string]$Prefix
	)
	
	$Stopwatch.Stop()
	if ($Prefix -eq "") {
		Write-Host ("`nFinished in {0} hours {1} minutes {2} seconds ({3} total seconds)." -f `
		$Stopwatch.Elapsed.Hours, `
		$Stopwatch.Elapsed.Minutes, `
		$Stopwatch.Elapsed.Seconds, `
		$Stopwatch.Elapsed.TotalSeconds) -ForegroundColor Green
	} else {
		Write-Host ("`n($($Prefix)) Finished in {0} hours {1} minutes {2} seconds ({3} total seconds)." -f `
		$Stopwatch.Elapsed.Hours, `
		$Stopwatch.Elapsed.Minutes, `
		$Stopwatch.Elapsed.Seconds, `
		$Stopwatch.Elapsed.TotalSeconds) -ForegroundColor Green
	}

}
#######################################################################