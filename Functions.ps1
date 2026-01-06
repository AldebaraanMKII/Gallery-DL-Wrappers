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
function Handle-GalleryDlExitCode {
    param (
        [int]$ExitCode
    )
    if ($ExitCode -eq 0) {
        return 'success'
    }

    Write-Host "gallery-dl process exited with code: $ExitCode" -ForegroundColor Red
    $errorMessage = switch ($ExitCode) {
        1   { "unspecified error" }
        2   { "cmdline arguments error" }
        4   { "http error" }
        8   { "challenge error (Cloudflare or DDoS-Guard)" }
        16  { "auth / login error" }
        32  { "user input error" }
        128 { "os error" }
        default { "unknown error" }
    }
    Write-Host "Error Type: $errorMessage" -ForegroundColor Red

    if ($ExitCode -eq 4) { # HTTP error, often 404
        return 'not_found'
    } else {
        return 'error'
    }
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
				type TEXT,
				language TEXT,
				lang TEXT,
				post_date TEXT,
				artist TEXT,
				group_name TEXT,
				parody TEXT,
				characters TEXT,
				tags TEXT,
				count INTEGER,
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
				date TEXT,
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
			$createUrlTableQuery = "CREATE TABLE IF NOT EXISTS Data (last_quota_limit_date TEXT);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createUrlTableQuery
			
			$createUrlTableQuery = "CREATE TABLE IF NOT EXISTS URL (url TEXT PRIMARY KEY, last_fetch_date TEXT);"
			Invoke-SqliteQuery -DataSource $DatabasePath -Query $createUrlTableQuery
		
			$createTableQuery = "CREATE TABLE IF NOT EXISTS Galleries (
				gid INTEGER PRIMARY KEY,
				token TEXT,
				title TEXT,
				title_jpn TEXT,
				eh_category TEXT,
				uploader TEXT,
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
		}
	}
}
#######################################################################