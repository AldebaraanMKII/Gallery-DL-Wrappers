<#
.SYNOPSIS
    A consolidated script for managing post downloads from Pixiv.

.DESCRIPTION
    This script provides a centralized set of tools for fetching post metadata, importing it into a SQLite database,
    downloading posts, and marking favorites. It is a merger of the original separate scripts into a single,
    menu-driven utility.

.NOTES
    Author: Gemini
    Date: 2025-12-09
#>
[CmdletBinding()]
param (
    [string]$Function,
    [string]$Query
)
##########################################################################
#region Configuration
. "$PSScriptRoot/(config) Pixiv.ps1"
. "$PSScriptRoot/Functions.ps1"
$AbsoluteConfigPath = Resolve-Path -Path $GalleryDlConfigLocation
$AbsoluteCachePath = Resolve-Path -Path $CacheFilePath
$AbsoluteCookiePath = Resolve-Path -Path $CookieFilePath
#endregion
##########################################################################
#region Helper Functions
function New-ComicInfoXml {
    param(
        [Parameter(Mandatory=$true)]
        [psobject]$Post,
        [Parameter(Mandatory=$true)]
        [string]$DestinationPath
    )

    try {
        $comicInfoPath = Join-Path -Path $DestinationPath -ChildPath "ComicInfo.xml"
        if (-not (Test-Path -Path (Split-Path $comicInfoPath -Parent))) {
            New-Item -ItemType Directory -Path (Split-Path $comicInfoPath -Parent) -Force | Out-Null
        }
        $xml = New-Object -TypeName System.Xml.XmlDocument
        $xml.LoadXml('<?xml version="1.0" encoding="UTF-8"?><ComicInfo xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"></ComicInfo>')

        $root = $xml.ComicInfo
        $root.AppendChild($xml.CreateElement("Title")).InnerText = $Post.title
        $root.AppendChild($xml.CreateElement("Series")).InnerText = $Post.title
        $root.AppendChild($xml.CreateElement("Summary")).InnerText = "Type: $($Post.type)`nPages: $($Post.page_count)`nArtist: $($Post.user_name)`nUser ID: $($Post.user_id)`nSanity Level: $($Post.sanity_level)`nAI Type: $($Post.illust_ai_type)`nBook Style: $($Post.illust_book_style)`nRating: $($Post.rating)`nCaption: $($Post.caption)"
        $root.AppendChild($xml.CreateElement("Writer")).InnerText = $Post.user_name
        $root.AppendChild($xml.CreateElement("Penciller")).InnerText = $Post.user_name
        $root.AppendChild($xml.CreateElement("Translator")).InnerText = "N/A" # Pixiv does not have a direct language field
        $root.AppendChild($xml.CreateElement("Genre")).InnerText = $Post.tags
        $root.AppendChild($xml.CreateElement("Web")).InnerText = "https://www.pixiv.net/en/artworks/$($Post.post_id)"
        
        $tyNamespace = "http://www.w3.org/2001/XMLSchema"
        $publishingStatus = $xml.CreateElement("ty", "PublishingStatusTachiyomi", $tyNamespace)
        $publishingStatus.InnerText = "Completed"
        $root.AppendChild($publishingStatus)

        $categories = $xml.CreateElement("ty", "Categories", $tyNamespace)
        $categories.InnerText = "pixiv"
        $root.AppendChild($categories)

        $date = [datetime]::ParseExact($Post.date, "yyyy-MM-dd HH:mm:ss", $null)
        $root.AppendChild($xml.CreateElement("Day")).InnerText = $date.Day
        $root.AppendChild($xml.CreateElement("Month")).InnerText = $date.Month
        $root.AppendChild($xml.CreateElement("Year")).InnerText = $date.Year

        $xml.Save($comicInfoPath)
        Write-Host "Successfully created ComicInfo.xml for post: $($Post.title)" -ForegroundColor Green
    }
    catch {
        Write-Host "Error: An error occurred in New-ComicInfoXml for post '$($Post.title)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
##########################################################################
function New-DetailsJson {
    param(
        [Parameter(Mandatory=$true)]
        [psobject]$Post,
        [Parameter(Mandatory=$true)]
        [string]$GalleryMainFolder,
        [Parameter(Mandatory=$true)]
        [string]$GalleryChapterFolder # Needed for cover image logic
    )

    try {
        $detailsJsonPath = Join-Path -Path $GalleryMainFolder -ChildPath "details.json"
        $detailsJsonContent = @{
            title = $Post.title
            artist = $Post.user_name
            description = $Post.caption
            genre = $Post.tags -split ', '
            status = 2
            "_status values" = @("0 = Unknown", "1 = Ongoing", "2 = Completed", "3 = Licensed")
        } | ConvertTo-Json -Depth 3
        [System.IO.File]::WriteAllText($detailsJsonPath, $detailsJsonContent, [System.Text.UTF8Encoding]::new($false))

        Write-Host "Successfully created details.json for post: $($Post.title)" -ForegroundColor Green
    }
    catch {
        Write-Host "Error: An error occurred in New-DetailsJson for post '$($Post.title)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
##########################################################################
function Archive-Metadata-Files {
    param (
        [string]$MetadataDirectory,
        [string]$DirectoryLabel,
        [string]$CurrentDate
    )
    $archiveName = "Pixiv_Metadata_($($DirectoryLabel))_$($CurrentDate).7z"

    if (-not (Test-Path -Path $MetadataArchiveFolder)) {
        New-Item -Path $MetadataArchiveFolder -ItemType Directory -Force | Out-Null
    }
    $archivePathName = Join-Path $MetadataArchiveFolder $archiveName
    if ((Get-ChildItem -Path $MetadataDirectory -ErrorAction SilentlyContinue).Count -gt 0) {
        if (Get-Command 7z -ErrorAction SilentlyContinue) {
            Write-Host "Archiving metadata files to $archiveName..." -ForegroundColor Blue
            $process = Start-Process 7z -ArgumentList "a", "-t7z", "`"$archivePathName`"", "`"$($MetadataDirectory)`"" -Wait -NoNewWindow -PassThru -RedirectStandardOutput "$env:TEMP\7z_out.txt" 
            if ($process.ExitCode -eq 0) {
                Write-Host "Successfully created archive: $archivePathName" -ForegroundColor Green
            } else {
                Write-Host "7-Zip failed with exit code $($process.ExitCode)." -ForegroundColor Red
                Write-Host "The processed metadata files are located in: $MetadataDirectory" -ForegroundColor Yellow
            }
        } else {
            Write-Host "7-Zip (7z.exe) not found in PATH. Skipping archiving." -ForegroundColor Yellow
            Write-Host "The processed metadata files are located in: $MetadataDirectory" -ForegroundColor Yellow
        }
    } else {
        Write-Host "No metadata files to archive." -ForegroundColor Yellow
    }
}
##########################################################################
function Add-Metadata-To-Database {
    param (
        [string]$MetadataDirectory,
        [string]$DatabasePath,
        [string]$DirectoryLabel
    )
    Write-Host "Preparing posts for database insertion..." -ForegroundColor Blue
    $infoFiles = Get-ChildItem -Path $MetadataDirectory -Filter "*.json" -Recurse
    $insertQueries = @()

    foreach ($file in $infoFiles) {
        try {
            $jsonContent = Get-Content -LiteralPath $file.FullName | ConvertFrom-Json
            if ($null -eq $jsonContent) {
                Write-Host "Error: Could not read or parse JSON file: $($file.FullName)" -ForegroundColor Red
                continue
            }
            $checkQuery = "SELECT 1 FROM Posts WHERE post_id = $($jsonContent.id)"
            $exists = Invoke-SqliteQuery -DataSource $DatabasePath -Query $checkQuery
            if ($exists) {
                Write-Host "(Skip) Post ID $($jsonContent.id) already exists in the database." -ForegroundColor Yellow
                continue
            }
            $fixed_Title = $jsonContent.title -replace "'", "''"
            $fixed_user_name = $jsonContent.user.name -replace "'", "''"
            $fixed_user_name = ($fixed_user_name -replace '[\\/:*?"<>|]', '') -replace '[\. ]+$',''   #remove special characters for folder names
            $filteredTags = $jsonContent.tags | Where-Object { $_ -ne "R-18" }
            $fixed_tags = ($filteredTags -join ', ') -replace "'", "''"
            $fixed_caption = $jsonContent.caption -replace "'", "''"
            $FixedDirectoryLabel = $DirectoryLabel -replace "'", "''"
            $insertData = @{
                post_id = $jsonContent.id
                title = $fixed_Title
                type = $jsonContent.type
                user_name = $fixed_user_name
                user_id = $jsonContent.user.id
                date = $jsonContent.date
            }
            if ($AddTagsToDatabase) {
                $insertData.Add('tags', $fixed_tags)
            }
            if ($AddCaptionToDatabase) {
                $insertData.Add('caption', $fixed_caption)
            }
            $insertData.Add('page_count', [int]$jsonContent.page_count)
            $insertData.Add('sanity_level', [int]$jsonContent.sanity_level)
            $insertData.Add('illust_ai_type', [int]$jsonContent.illust_ai_type)
            $insertData.Add('illust_book_style', [int]$jsonContent.illust_book_style)
            $insertData.Add('rating', $jsonContent.rating)

            $columns = $insertData.Keys -join ', '
            $values = ($insertData.GetEnumerator() | ForEach-Object {
                if ($_.Value -is [int] -or $_.Value -is [double] -or $_.Value -is [decimal]) {
                    $_.Value
                } else {
                    "'$($_.Value)'"
                }
            }) -join ', '
            $insertQueries += "INSERT INTO Posts ($columns) VALUES ($values);"
            Write-Host "Found new post $($jsonContent.id)..." -ForegroundColor Green
        }
        catch {
            Write-Host "Error: An error occurred while processing file '$($file.FullName)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
        }
    }

    if ($insertQueries.Count -gt 0) {
        Write-Host "Executing transaction to insert $($insertQueries.Count) posts..." -ForegroundColor Blue
        $transactionQuery = "BEGIN TRANSACTION;`n" + ($insertQueries -join "`n") + "`nCOMMIT;"
        Invoke-SqliteQuery -DataSource $DatabasePath -Query $transactionQuery
        Write-Host "Successfully inserted $($insertQueries.Count) new posts into the database." -ForegroundColor Green
    } else {
        Write-Host "No new posts to insert into the database." -ForegroundColor Yellow
    }
}
##########################################################################
function Create-Database-If-It-Doesnt-Exist {
	$dbExisted = Test-Path -Path $DatabasePath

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

	if (-not $dbExisted) {
		Write-Host "Database created at: $DatabasePath" -ForegroundColor Green
	}
    
    # Add profile_image column to Usernames table if it doesn't exist
	$columns = Invoke-SqliteQuery -DataSource $DatabasePath -Query "PRAGMA table_info(Usernames);"
	if ($columns -and -not ($columns.name -contains 'profile_image')) {
		Invoke-SqliteQuery -DataSource $DatabasePath -Query "ALTER TABLE Usernames ADD COLUMN profile_image TEXT;"
		Write-Host "Upgraded database: Added 'profile_image' column to Usernames table." -ForegroundColor Green
	}
}
#endregion
##########################################################################
#region MainFunctions
##########################################################################
function Invoke-PostDL {
    <#
    .SYNOPSIS
        Processes a list of URLs to generate and execute gallery-dl commands for metadata fetching for Pixiv posts.
    #>
    try {
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()

        foreach ($item in $UrlList) {
            $Label = $item[0] -replace "'", ""
            $Label = ($Label -replace '[\\/:*?"<>|]', '')
            $URL = $item[1]
            # Use the global $DownloadPath from (config) Pixiv.ps1

            # Extract username and user_id from the URL or Label
            $username = $Label.Split(' ')[0] # Using Label as username
            $username = ($username -replace '[\\/:*?"<>|]', '') -replace '[\. ]+$',''   #remove special characters for folder names
            $match = [regex]::Match($URL, 'pixiv\.net\/en\/users\/(\d+)')
            $user_id = if ($match.Success) { [int]$match.Groups[1].Value } else { $null }
##########################################################################
            # Fetch both fields in one query
            $Query = "SELECT deleted, last_fetch_date, profile_image FROM Usernames WHERE user_id = $user_id"
            $query_result = Invoke-SqliteQuery -DataSource $DatabasePath -Query $Query
            
            if (-not $query_result) {
                Write-Host "`nUser $Label not found in database. Adding..." -ForegroundColor Cyan
                # Handle as a new user (no cooldown, default date)
                $dateFilter = '2000, 1, 1, 0, 0, 0'
            } else {
##########################################################################
                $deleted = $query_result.deleted
                if ($deleted -eq 0) {
                    $lastFetchDate = $query_result.last_fetch_date
            
                    if (-not $lastFetchDate) {
                        $dateFilter = '2000, 1, 1, 0, 0, 0'
                    } else {
                        $date = [datetime]::ParseExact($lastFetchDate, "yyyy-MM-dd HH:mm:ss", $null)
                        $dateFilter = "$($date.Year), $($date.Month), $($date.Day), $($date.Hour), $($date.Minute), $($date.Second)"
            
                        # Check cooldown
                        $timeSinceLastFetch = (New-TimeSpan -Start $date -End (Get-Date)).TotalSeconds
                        if ($timeSinceLastFetch -lt $GalleryDLMetadataCooldownSeconds) {
                            Write-Host "Skipping $Label. Last fetch was $($timeSinceLastFetch) seconds ago, which is less than the $GalleryDLMetadataCooldownSeconds second cooldown." -ForegroundColor Yellow
                            continue    #go to next item
                        }
                    }
                } else {
                    Write-Host "Skipping deleted user $Label." -ForegroundColor Yellow
                    continue    #go to next item
                }
            }
##########################################################################
			$currentDate = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
			
			Write-Host "`nProcessing: $Label" -ForegroundColor Blue
            $command = "$GalleryDLPath --config `"$AbsoluteConfigPath`" -o extractor.pixiv.cookies=`"$AbsoluteCookiePath`" -o cache.file=`"$AbsoluteCachePath`" -d `"$DownloadPath`" -o directory='[""MetadataTemp"", ""$Label""]' --post-filter 'datetime($dateFilter) <= date or terminate()' "
            if ($CreateMetadataJson) {
                # $command += "--write-info-json "
                $command += "-P 'metadata@post' "
                $command += "-O filename='[{user['name']}] ({id}) {title}.json' "
                $command += "-O exclude='[`"frames`"]' "
                # $command += "--post-range 1 "
            }
            $command += "--no-download `"$URL`""
			
			Write-Host "Executing command: $command" -ForegroundColor Blue
			
            # Invoke-Expression -Command $command *>&1
            Invoke-Expression -Command $command
            $result = Handle-GalleryDlExitCode -ExitCode $LASTEXITCODE
            # $result = 'success'
##########################################################################
            if ($result -eq 'success') {
                # now update profile_image if needed
                $profileImageUrl = $null
                $metadataTempDir = Join-Path -Path $DownloadPath -ChildPath "MetadataTemp\$Label"
######################## 
                $firstJsonFile = Get-ChildItem -Path $metadataTempDir -Filter "*.json" -Recurse | Select-Object -First 1
                if ($firstJsonFile) {
                    $jsonContent = Get-Content -LiteralPath $firstJsonFile.FullName | ConvertFrom-Json
                    #update username with actual username if it uses the the ID as label/username
                    if ($jsonContent.user.name) {
                        if ($Label -eq $user_id) {
                            $username = $jsonContent.user.name                        
                            $username = ($username -replace '[\\/:*?"<>|]', '') -replace '[\. ]+$',''   #remove special characters for folder names

                            # Update the label in the config file
                            $configPath = "$PSScriptRoot/(config) Pixiv.ps1"
                            $configContent = Get-Content -Path $configPath -Raw
                            $oldEntry = "@(`"$Label`", `"https://www.pixiv.net/en/users/$user_id`")"
                            $newEntry = "@(`"$username`", `"https://www.pixiv.net/en/users/$user_id`")"
                            $configContent = $configContent -replace [regex]::Escape($oldEntry), $newEntry
                            Set-Content -Path $configPath -Value $configContent
                            Write-Host "Updated username in config file for user ID $user_id to $username" -ForegroundColor Green
                        }
                    }
##########################################################################
                    #Profile image found
                    if ($jsonContent.user.profile_image_urls.medium) {
                        $profileImageUrl = $jsonContent.user.profile_image_urls.medium
                        $updateQuery = "INSERT OR REPLACE INTO Usernames (user_id, username, profile_image, last_fetch_date, deleted) VALUES ($user_id, '$username', '$profileImageUrl', '$currentDate', 0);"
                        Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
                    #not found
                    } else {
                        $updateQuery = "INSERT OR REPLACE INTO Usernames (user_id, username, profile_image, last_fetch_date, deleted) VALUES ($user_id, '$username', NULL, '$currentDate', 0);"
                        Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
                    }
##########################################################################
                    #change metadata directory name to match actual username
                    if ($Label -eq $user_id) {
                        Rename-Item -Path $metadataTempDir -NewName $username
                    }
##########################################################################
                #deal with cases of users with 0 works, thus no json is generated
                } else {
                    Write-Host "No new content found for user..." -ForegroundColor Yellow
                    if (-not $query_result) {
                        $updateQuery = "INSERT OR REPLACE INTO Usernames (user_id, username, profile_image, last_fetch_date, deleted) VALUES ($user_id, '$username', NULL, '$currentDate', 0);"
                    } else {
                        $profileImageUrl = $query_result.profile_image
                        $updateQuery = "INSERT OR REPLACE INTO Usernames (user_id, username, profile_image, last_fetch_date, deleted) VALUES ($user_id, '$username', '$profileImageUrl', '$currentDate', 0);"
                    }
                }
##########################################################################
            } elseif ($result -eq 'not_found') {
                Write-Host "Marking as deleted due to 404 error: $username (ID: $user_id)" -ForegroundColor Yellow
                $updateQuery = "INSERT OR REPLACE INTO Usernames (user_id, username, last_fetch_date, deleted) VALUES ($user_id, '$username', '$currentDate', 1);"
                Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
            }
        }
		$stopwatch_main.Stop()
		Write-Host "`nFinished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
    }
    catch {
        Write-Host "Error: An unexpected error occurred in Invoke-PostDL (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
##########################################################################
function Import-PostInfo {
    <#
    .SYNOPSIS
        Imports post metadata from info.json files into a SQLite database.
    #>
    try {
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()
        $CurrentDate = Get-Date -Format "yyyyMMdd_HHmmss"
			
			
		$MetadataBaseDir = Join-Path -Path "$DownloadPath" -ChildPath "MetadataTemp"
##########################################################################
        if (Test-Path -Path $MetadataBaseDir) {
            $labelDirs = Get-ChildItem -Path $MetadataBaseDir -Directory

            if ($labelDirs) {
                foreach ($labelDir in $labelDirs) {
                    $MetadataDir = $labelDir.FullName
                    $DirectoryLabel = $labelDir.Name
					Write-Host "`nProcessing $MetadataDir..." -ForegroundColor Blue
					
					$infoFiles = Get-ChildItem -Path $MetadataDir -Filter "*.json" -Recurse
				
					if ($infoFiles) {
						$DirectoryLabel = Split-Path -Leaf $MetadataDir
						if ($MetadataArchive) {
							Archive-Metadata-Files -MetadataDirectory $MetadataDir -DirectoryLabel $DirectoryLabel -CurrentDate $CurrentDate
						}
						Add-Metadata-To-Database -MetadataDirectory $MetadataDir -DatabasePath $DatabasePath -DirectoryLabel $DirectoryLabel
						
					} else {
						Write-Host "No .json files were found to process in $MetadataDir." -ForegroundColor Yellow
					}
##########################################################################
				}
				if ($MetadataDeletion) {
					Remove-Item -Path $MetadataBaseDir -Recurse -Force
				}
			} else {
                Remove-Item -Path $MetadataBaseDir -Recurse -Force
                Write-Host "No subdirectories found in $MetadataBaseDir. Skipping metadata import." -ForegroundColor Yellow
            }
##########################################################################
        } else {
            Write-Host "Directory $MetadataDir doesn't exist. Skipping..." -ForegroundColor Yellow
        }

		$stopwatch_main.Stop()
		Write-Host "Finished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
    }
    catch {
        Write-Host "Error: An unexpected error occurred in Import-PostInfo (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
##########################################################################
function Download-Post {
    <#
    .SYNOPSIS
        Downloads posts and creates ComicInfo.xml files based on a SQLite database.
    #>
    param (
        [string]$WhereClause
    )
    try {
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()

        if (-not ($WhereClause)) {
			Write-Host "Available columns for query: post_id [int], title [string], type [string], user_name [string], user_id [int], date [string], tags [string], caption [string], page_count [int], sanity_level [int], illust_ai_type [int], illust_book_style [int], rating [string], downloaded [int|0/1], favorite [int|0/1], deleted [int|0/1]" -ForegroundColor Green
			
            $WhereClause = Read-Host "Enter WHERE clause for download"
        }

        $query = "SELECT * FROM Posts WHERE $WhereClause"
        $posts = Invoke-SqliteQuery -DataSource $DatabasePath -Query $query
		Write-Host "`nFound $posts.Count posts..." -ForegroundColor Cyan
##########################################################################
        foreach ($post in $posts) {
            try {
                $postId = $post.post_id
                $postTitle = $post.title
                $postUrl = "https://www.pixiv.net/en/artworks/$($postId)"

                Write-Host "`nProcessing post: $postTitle" -ForegroundColor Blue
##########################################################################
                #region Path and Filename Resolution
                $dbColumns = "post_id", "title", "type", "user_name", "user_id", "date", "tags", "caption", "page_count", "sanity_level", "illust_ai_type", "illust_book_style", "rating"
                
                # Resolve directory path using PowerShell
                $psResolvedDirectory = $DirectoryVariable
                foreach ($prop in $post.PSObject.Properties) {
                    if ($prop.Name -eq 'date') {
                        $match = [regex]::Match($psResolvedDirectory, '%date_([^%]+)%')
                        if ($match.Success) {
                            $dateFormat = $match.Groups[1].Value
                            $formattedDate = (Get-Date $post.date).ToString($dateFormat)
                            $psResolvedDirectory = $psResolvedDirectory -replace $match.Value, $formattedDate
                        }
                    } else {
                        $placeholder = "%$($prop.Name)%"
                        $psResolvedDirectory = $psResolvedDirectory -replace $placeholder, $prop.Value
                        if ($prop.Name -eq 'post_id') {
                            $psResolvedDirectory = $psResolvedDirectory -replace '%post_id%', $prop.Value
                        }
                    }
                }

                # Replace %unix_timestamp% with actual value
                $unixTimestamp = [long]([datetime]::Parse($post.date).Subtract((Get-Date "1970-01-01")).TotalSeconds)
                $psResolvedDirectory = $psResolvedDirectory -replace '%unix_timestamp%', $unixTimestamp

                $invalidPathChars = [System.IO.Path]::GetInvalidPathChars()
                $invalidFileNameChars = [System.IO.Path]::GetInvalidFileNameChars()
                $allInvalidChars = ($invalidPathChars + $invalidFileNameChars | Where-Object { $_ -ne '/' -and $_ -ne '\' } | Select-Object -Unique) -join ''
                $regex = "[$([regex]::Escape($allInvalidChars))]"
                $sanitizedDirectoryName = $psResolvedDirectory -replace $regex, ''
                
                $galleryMainFolder = Join-Path -Path $DownloadPath -ChildPath $sanitizedDirectoryName
                $galleryChapterFolder = if ($TachiyomiCompatibility) { 
                    # Resolve chapter folder path using PowerShell
                    $psResolvedChapterFolder = $TachiyomiChapterFolderVariable
                    foreach ($prop in $post.PSObject.Properties) {
                        if ($prop.Name -eq 'date') {
                            $match = [regex]::Match($psResolvedChapterFolder, '%date_([^%]+)%')
                            if ($match.Success) {
                                $dateFormat = $match.Groups[1].Value
                                $formattedDate = (Get-Date $post.date).ToString($dateFormat)
                                $psResolvedChapterFolder = $psResolvedChapterFolder -replace $match.Value, $formattedDate
                            }
                        } else {
                            $placeholder = "%$($prop.Name)%"
                            $psResolvedChapterFolder = $psResolvedChapterFolder -replace $placeholder, $prop.Value
                            if ($prop.Name -eq 'post_id') {
                                $psResolvedChapterFolder = $psResolvedChapterFolder -replace '%post_id%', $prop.Value
                            }
                        }
                    }
                    $unixTimestamp = [long]([datetime]::Parse($post.date).Subtract((Get-Date "1970-01-01")).TotalSeconds)
                    $psResolvedChapterFolder = $psResolvedChapterFolder -replace '%unix_timestamp%', $unixTimestamp

                    $sanitizedChapterFolderName = $psResolvedChapterFolder -replace $regex, ''
                    Join-Path -Path $galleryMainFolder -ChildPath $sanitizedChapterFolderName
                } else { 
                    $galleryMainFolder 
                }

                # Prepare filename format for gallery-dl
                # First, resolve all placeholders that can be resolved from the database
                $gdlFilenameFormat = $FilenameVariable
                foreach ($prop in $post.PSObject.Properties) {
                    if ($prop.Name -eq 'date') {
                        $match = [regex]::Match($gdlFilenameFormat, '%date_([^%]+)%')
                        if ($match.Success) {
                            $dateFormat = $match.Groups[1].Value
                            $formattedDate = (Get-Date $post.date).ToString($dateFormat)
                            $gdlFilenameFormat = $gdlFilenameFormat -replace $match.Value, $formattedDate
                        }
                    } else {
                        $placeholder = "%$($prop.Name)%"
                        $gdlFilenameFormat = $gdlFilenameFormat -replace $placeholder, $prop.Value
                    }
                }
                # Replace %unix_timestamp% with actual value
                $unixTimestamp = [long]([datetime]::Parse($post.date).Subtract((Get-Date "1970-01-01")).TotalSeconds)
                $gdlFilenameFormat = $gdlFilenameFormat -replace '%unix_timestamp%', $unixTimestamp
                # Also handle %post_id% alias, as post_id is the actual column name
                $gdlFilenameFormat = $gdlFilenameFormat -replace '%post_id%', $post.post_id
                # Second, convert any remaining script-specific placeholders to gallery-dl format
                # This is mainly for numbering placeholders that gallery-dl must handle
                $gdlFilenameFormat = $gdlFilenameFormat -replace '%num%', '{num:A+1}'
                # $gdlFilenameFormat = $gdlFilenameFormat -replace '%page_count%', '{page_count}'
                $gdlFilenameFormat = $gdlFilenameFormat -replace '%page_count%', $post.page_count
                $gdlFilenameFormat = $gdlFilenameFormat -replace '%extension%', '{extension}'
##########################################################################
                $gdlMetadataFilenameFormat = $MetadataFilenameVariable
                foreach ($prop in $post.PSObject.Properties) {
                    if ($prop.Name -eq 'date') {
                        $match = [regex]::Match($gdlMetadataFilenameFormat, '%date_([^%]+)%')
                        if ($match.Success) {
                            $dateFormat = $match.Groups[1].Value
                            $formattedDate = (Get-Date $post.date).ToString($dateFormat)
                            $gdlMetadataFilenameFormat = $gdlMetadataFilenameFormat -replace $match.Value, $formattedDate
                        }
                    } else {
                        $placeholder = "%$($prop.Name)%"
                        $gdlMetadataFilenameFormat = $gdlMetadataFilenameFormat -replace $placeholder, $prop.Value
                    }
                }
                $gdlMetadataFilenameFormat = $gdlMetadataFilenameFormat -replace '%post_id%', $post.post_id
                $gdlMetadataFilenameFormat += ".json"
                #endregion
##########################################################################
                $gdlArgs = @(
                    "--config", $AbsoluteConfigPath,
                    "-o", "extractor.pixiv.cookies=$AbsoluteCookiePath",
                    "-o", "cache.file=$AbsoluteCachePath",
                    "-d", $galleryChapterFolder,
                    "-f", $gdlFilenameFormat,
                    "-o", "directory=."
                )
                if ($CreateMetadataJson) {
                    # $gdlArgs += "--write-info-json"
                    $gdlArgs += "-P", "metadata@post"
                    $gdlArgs += "-O", "filename=$gdlMetadataFilenameFormat"
                    $gdlArgs += "-O", "exclude='[`"frames`"]'"
                }
				
				$gdlArgs += $postUrl
				
                Write-Host "Executing command: $GalleryDLPath $($gdlArgs -join ' ')" -ForegroundColor Cyan
                & $GalleryDLPath $gdlArgs
                $result = Handle-GalleryDlExitCode -ExitCode $LASTEXITCODE
##########################################################################
                if ($result -eq 'success') {
                    Write-Host "Successfully downloaded post: $postTitle" -ForegroundColor Green

                    if ($SaveCaptionTXT) {
						if (-not ([string]::IsNullOrEmpty($post.caption))) {
							$PostUsername = $post.user_name
							
								# Prepare filename for caption TXT
								$resolvedCaptionTXTFilename = $CaptionTXTFilename
								foreach ($prop in $post.PSObject.Properties) {
									if ($prop.Name -eq 'date') {
										$match = [regex]::Match($resolvedCaptionTXTFilename, '%date_([^%]+)%')
										if ($match.Success) {
											$dateFormat = $match.Groups[1].Value
											$formattedDate = (Get-Date $post.date).ToString($dateFormat)
											$resolvedCaptionTXTFilename = $resolvedCaptionTXTFilename -replace $match.Value, $formattedDate
										}
									} else {
										$placeholder = "%$($prop.Name)%"
										$resolvedCaptionTXTFilename = $resolvedCaptionTXTFilename -replace $placeholder, $prop.Value
									}
								}
								# Also handle %post_id% alias, as post_id is the actual column name
								$resolvedCaptionTXTFilename = $resolvedCaptionTXTFilename -replace '%post_id%', $post.post_id
								# Remove invalid characters for filename
								$invalidFileNameChars = [System.IO.Path]::GetInvalidFileNameChars()
								$regexInvalidChars = "[$([regex]::Escape($invalidFileNameChars))]"
								$sanitizedCaptionTXTFilename = ($resolvedCaptionTXTFilename -replace $regexInvalidChars, '') + ".txt"

								$captionPath = Join-Path -Path $galleryChapterFolder -ChildPath $sanitizedCaptionTXTFilename
								[System.IO.File]::WriteAllText($captionPath, $post.caption, [System.Text.UTF8Encoding]::new($false))
								Write-Host "Successfully saved caption to `"$captionPath`"" -ForegroundColor Green
							catch {
								Write-Host "Error: Failed to save caption for post '$postTitle'.`n$($_.Exception.Message)" -ForegroundColor Red
							}
						}
					}

                    if ($TachiyomiCompatibility) {
                        New-DetailsJson -Post $post -GalleryMainFolder $galleryMainFolder -GalleryChapterFolder $galleryChapterFolder
                        New-ComicInfoXml -Post $post -DestinationPath $galleryChapterFolder
						
                        # Download profile image as cover
                        $profileImageUrl = (Invoke-SqliteQuery -DataSource $DatabasePath -Query "SELECT profile_image FROM Usernames WHERE user_id = $($post.user_id)").profile_image
                        if (-not ([string]::IsNullOrEmpty($profileImageUrl))) {
                            $existingCover = Get-ChildItem -Path $galleryMainFolder -Filter "cover.*" | Select-Object -First 1
                            if ($existingCover) {
                                Write-Host "Cover image already exists: $($existingCover.Name). Skipping download." -ForegroundColor Yellow
                            } else {
                                $coverArgs = @(
                                    "--config", $AbsoluteConfigPath,
                                    "-o", "extractor.pixiv.cookies=$AbsoluteCookiePath",
                                    "-o", "cache.file=$AbsoluteCachePath",
                                    "-d", $galleryMainFolder,
                                    "-f", "cover.{extension}",
                                    "-o", "directory=.",
                                    $profileImageUrl
                                )
                                Write-Host "Downloading cover image..." -ForegroundColor Cyan
                                & $GalleryDLPath $coverArgs
                                if ($LASTEXITCODE -eq 0) {
                                    Write-Host "Successfully downloaded cover image." -ForegroundColor Green
                                } else {
                                    Write-Host "Failed to download cover image. Exit code: $LASTEXITCODE" -ForegroundColor Yellow
                                }
                            }
                        } else {
                            Write-Host "No profile image URL found for user $($post.user_name). Skipping cover download." -ForegroundColor Yellow
                        }
                    }
##########################################################################
                    $updateQuery = "UPDATE Posts SET downloaded = 1 WHERE post_id = $postId"
                    Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
                    Write-Host "Successfully updated database for post: $postTitle" -ForegroundColor Green
                }
                elseif ($result -eq 'not_found') {
                    Write-Host "Marking post as deleted due to 404 error: $postTitle" -ForegroundColor Yellow
                    $updateQuery = "UPDATE Posts SET deleted = 1 WHERE post_id = $postId"
                    Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
                }
                else {
                    Write-Host "Skipping ComicInfo.xml creation and database update for $postTitle due to previous errors." -ForegroundColor Yellow
                }
            }
            catch {
                Write-Host "Error: An error occurred while processing post '$($post.title)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
            }
        }
##########################################################################
		$stopwatch_main.Stop()
		Write-Host "Finished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
    }
    catch {
        Write-Host "Error: An unexpected error occurred in Download-Post (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
##########################################################################
function Mark-FavoritePosts {
    <#
    .SYNOPSIS
        Scans specified directories for posts and marks them as favorites in the SQLite database.
    #>
    try {
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()
        if (-not $FavoriteDirectories) {
            Write-Host "Warning: No favorite directories specified in config.ps1. Skipping favorite marking." -ForegroundColor Yellow
        }
        else {
            foreach ($favDir in $FavoriteDirectories) {
                Write-Host "Scanning favorite directory: $favDir" -ForegroundColor Blue
                $infoFiles = Get-ChildItem -Path $favDir -Filter "*.json" -Recurse | Where-Object { $_.Name -ne "details.json" }

                foreach ($file in $infoFiles) {
                    try {
                        $jsonContent = Get-Content -Path $file.FullName | ConvertFrom-Json
                        $postId = $jsonContent.id

                        if ($postId) {
                            $checkQuery = "SELECT 1 FROM Posts WHERE post_id = $postId"
                            $exists = Invoke-SqliteQuery -DataSource $DatabasePath -Query $checkQuery

                            if ($exists) {
                                $updateQuery = "UPDATE Posts SET favorite = 1 WHERE post_id = $postId"
                                Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
                                Write-Host "Post with ID $postId marked as favorite." -ForegroundColor Green
                            }
                            else {
                                Write-Host "Warning: Post with ID $postId found in favorite directory but not in database. Skipping." -ForegroundColor Yellow
                            }
                        }
                        else {
                            Write-Host "Warning: info.json file in '$($file.DirectoryName)' does not contain an id. Skipping." -ForegroundColor Yellow
                        }
                    }
                    catch {
                        Write-Host "Error: An error occurred while processing file '$($file.FullName)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
                    }
                }
            }
        }
    }
    catch {
        Write-Host "Error: An unexpected error occurred in Mark-FavoritePosts (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
##########################################################################
function Search-Database {
    param (
        [string]$WhereClause
    )
    <#
    .SYNOPSIS
        Allows users to search the SQLite database using custom SQL queries.
    #>
    try {
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()

        Write-Host "Available columns for search: post_id [int], title [string], type [string], user_name [string], user_id [int], date [string], tags [string], caption [string], page_count [int], sanity_level [int], illust_ai_type [int], illust_book_style [int], rating [string], downloaded [int|0/1], favorite [int|0/1], deleted [int|0/1]" -ForegroundColor Green
        
        if (!($WhereClause)) {
            $whereClause = Read-Host "Enter WHERE clause to search the database (e.g., user_name = 'some_artist' AND page_count > 10)"
        }

        if ([string]::IsNullOrWhiteSpace($whereClause)) {
            Write-Host "Empty WHERE clause. Aborting search." -ForegroundColor Yellow
            return
        }

        $query = "SELECT * FROM Posts WHERE $whereClause"
        Write-Host "Executing query: $query" -ForegroundColor Blue
        $results = Invoke-SqliteQuery -DataSource $DatabasePath -Query $query

        if ($results) {
            Write-Host "`n--- Search Results ---" -ForegroundColor Green
            # $results | Format-Table -AutoSize

            # Example of more detailed display for post-like results
            if ($results[0] -is [psobject] -and $results[0].PSObject.Properties.Name -contains "post_id") {
                Write-Host "`n--- Detailed Post Results ---" -ForegroundColor Green
                foreach ($post in $results) {
                    # Write-Host "Post ID: $($post.post_id)"
                    # Write-Host "Title: $($post.title)"
                    # Write-Host "Username: $($post.user_name) (ID: $($post.user_id))"
                    # Write-Host "Type: $($post.type)"
                    # Write-Host "Post Date: $($post.date)"
                    # Write-Host "Page Count: $($post.page_count)"
                    # Write-Host "AI Type: $($post.illust_ai_type)"
                    # Write-Host "Rating: $($post.rating)"
                    # Write-Host "--------------------------------"
					
					Write-Color "Post ID: ", "$($post.post_id)" -Color Green, White
					Write-Color "Username: ", "$($post.user_name) (ID: $($post.user_id))" -Color Green, White
					Write-Color "Title: ", "$($post.title)" -Color Green, White
					if (![string]::IsNullOrEmpty($post.tags)) {
						Write-Color "Tags: ", "$($post.tags)" -Color Green, White
					}
					if (![string]::IsNullOrEmpty($post.caption)) {
						Write-Color "Caption: ", "$($post.caption)" -Color Green, White
					}
					Write-Color "Language: ", "$($post.language)" -Color Green, White
					Write-Color "Post Date: ", "$($post.date)" -Color Green, White
					Write-Color "Type: ", "$($post.type)" -Color Green, White
					Write-Color "Page Count: ", "$($post.page_count)" -Color Green, White
					# Write-Color "AI: ", "$($post.illust_ai_type)" -Color Green, White
					if ($post.illust_ai_type -eq 0) {
						Write-Color "AI: ", "no" -Color Green, White
					} elseif ($post.illust_ai_type -gt 0) {
						Write-Color "AI: ", "yes" -Color Green, White
					}
					Write-Color "Rating: ", "$($post.rating)" -Color Green, White
                    Write-Host "------------------------------------------" -ForegroundColor Green
                }
            }
        } else {
            Write-Host "No results found for the query." -ForegroundColor Yellow
        }

		$stopwatch_main.Stop()
		Write-Host "Finished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
    }
    catch {
        Write-Host "Error: An unexpected error occurred in Search-Database (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
#endregion
##########################################################################
#region Main Menu
function Show-Menu {
    # Clear-Host
    Write-Host "`n============== Gallery-DL Pixiv Post Manager ==============" -ForegroundColor Green
	Write-Color "1. ", "Fetch Post Metadata" -Color Green, Green
	Write-Color "2. ", "Import Post Info to DB" -Color Green, Green
	Write-Color "3. ", "Download Posts by SQL Query" -Color Green, Green
	Write-Color "4. ", "Search Database by SQL Query" -Color Green, Green
	Write-Color "5. ", "Mark Favorites" -Color Green, Green
	Write-Color "Q. ", "Quit" -Color Green, Green
    Write-Host "============================================================" -ForegroundColor Green
}
##########################################################################
Create-Database-If-It-Doesnt-Exist
Test-Modules
##########################################################################
if ($Function) {
	# Start logging
	$CurrentDate = Get-Date -Format "yyyyMMdd_HHmmss"
	Start-Transcript -Path "$PSScriptRoot/logs/Pixiv_$($CurrentDate).log" -Append
    switch ($Function) {
        'Invoke-PostDL' { Invoke-PostDL }
        'Import-PostInfo' { Import-PostInfo }
        'Download-Post' {
            if ([string]::IsNullOrWhiteSpace($Query)) {
                Write-Host "The -Query parameter is required for the Download-Post function." -ForegroundColor Red
            } else {
                Download-Post -WhereClause $Query
            }
        }
        'Search-Database' {
            if ([string]::IsNullOrWhiteSpace($Query)) {
                Write-Host "The -Query parameter is required for the Search-Database function." -ForegroundColor Red
            } else {
                Search-Database -WhereClause $Query
            }
        }
        'Mark-FavoritePosts' { Mark-FavoritePosts }
        default { Write-Host "Invalid function name: $Function" -ForegroundColor Red }
    }
	Stop-Transcript
    [console]::beep()
    Pause
##########################################################################
} else {
    while ($true) {
        Show-Menu
        $choice = Read-Host "Please select an option"
		
		# Start logging
		$CurrentDate = Get-Date -Format "yyyyMMdd_HHmmss"
		Start-Transcript -Path "$PSScriptRoot/logs/Pixiv_$($CurrentDate).log" -Append
        switch ($choice) {
            '1' { Invoke-PostDL }
            '2' { Import-PostInfo }
            '3' {
                Download-Post
            }
            '4' { Search-Database }
            '5' { Mark-FavoritePosts }
            'q' { return }
        }
		Stop-Transcript
        [console]::beep()
        Pause
    }
}
#endregion
##########################################################################
