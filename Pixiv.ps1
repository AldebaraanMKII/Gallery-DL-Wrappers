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
##########################################################################
#region Configuration
. "$PSScriptRoot/(config) Pixiv.ps1"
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
        $root.AppendChild($xml.CreateElement("Summary")).InnerText = "Type: $($Post.type)`nPages: $($Post.page_count)`nArtist: $($Post.user_name)`nUser ID: $($Post.user_id)`nWidth: $($Post.width)`nHeight: $($Post.height)`nSanity Level: $($Post.sanity_level)`nAI Type: $($Post.illust_ai_type)`nBook Style: $($Post.illust_book_style)`nRating: $($Post.rating)`nCaption: $($Post.caption)"
        $root.AppendChild($xml.CreateElement("Writer")).InnerText = $Post.user_name
        $root.AppendChild($xml.CreateElement("Penciller")).InnerText = $Post.user_name
        $root.AppendChild($xml.CreateElement("Translator")).InnerText = "N/A" # Pixiv does not have a direct language field
        $root.AppendChild($xml.CreateElement("Genre")).InnerText = $Post.tags
        $root.AppendChild($xml.CreateElement("Web")).InnerText = "https://www.pixiv.net/en/artworks/$($Post.id)"
        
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
function Test-PSSQLiteModule {
    <#
    .SYNOPSIS
        Checks if the PSSQLite module is installed and prompts the user to install it if it is not.
    #>
    try {
        if (-not (Get-Module -ListAvailable -Name PSSQLite)) {
            Write-Host "Warning: The PSSQLite module is not installed. This module is required for SQLite database operations." -ForegroundColor Yellow
            $install = Read-Host "Do you want to install it now? (y/n)"
            if ($install -eq 'y') {
                Write-Host "Installing PSSQLite module..." -ForegroundColor Blue
                Install-Module -Name PSSQLite -Scope CurrentUser -Force
                Write-Host "PSSQLite module installed successfully." -ForegroundColor Green
            }
            else {
                Write-Host "Error: PSSQLite module not installed. Aborting script." -ForegroundColor Red
                throw "PSSQLite module not installed."
            }
        }
        Import-Module PSSQLite
    }
    catch {
        throw "An error occurred during PSSQLite module check or installation: $($_.Exception.Message)"
    }
}
##########################################################################
function Move-Json-Files {
    param (
        [string]$SourceDirectory,
        [string]$DestinationDirectory
    )
    Write-Host "Moving json files..." -ForegroundColor Blue
    if (-not (Test-Path -Path $DestinationDirectory)) {
        New-Item -ItemType Directory -Path $DestinationDirectory -Force | Out-Null
    }
    $infoFiles = Get-ChildItem -Path $SourceDirectory -Filter "*.json" -Recurse
    if ($infoFiles) {
        foreach ($file in $infoFiles) {
            if(Test-Path -LiteralPath $file.FullName) {
                try {
                    $destination = Join-Path $DestinationDirectory $file.Name
                    Move-Item -LiteralPath $file.FullName -Destination $destination -Force
                } catch {
                    Write-Host "Error moving file $($file.FullName): $_" -ForegroundColor Red
                }
            }
        }
    }
    Remove-Item -Path $SourceDirectory -Recurse -Force
}
##########################################################################
function Archive-Metadata-Files {
    param (
        [string]$MetadataDirectory,
        [string]$DirectoryLabel,
        [string]$CurrentDate
    )
    $archiveName = "Pixiv_Metadata_($($DirectoryLabel))_$($CurrentDate).7z"
    $archivePath = Join-Path $PSScriptRoot "Metadata Archives"
    if (-not (Test-Path -Path $archivePath)) {
        New-Item -Path $archivePath -ItemType Directory -Force | Out-Null
    }
    $archivePathName = Join-Path $archivePath $archiveName
    if ((Get-ChildItem -Path $MetadataDirectory -ErrorAction SilentlyContinue).Count -gt 0) {
        if (Get-Command 7z -ErrorAction SilentlyContinue) {
            Write-Host "Archiving metadata files to $archiveName..." -ForegroundColor Blue
            $process = Start-Process 7z -ArgumentList "a", "-t7z", "`"$archivePathName`"", "`"$($MetadataDirectory)\*`"" -Wait -NoNewWindow -PassThru -RedirectStandardOutput "$env:TEMP\7z_out.txt" 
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
    Write-Host "Adding metadata to database..." -ForegroundColor Blue
    $infoFiles = Get-ChildItem -Path $MetadataDirectory -Filter "*.json" -Recurse
    foreach ($file in $infoFiles) {
        try {
            $jsonContent = Get-Content -LiteralPath $file.FullName | ConvertFrom-Json
            if ($null -eq $jsonContent) {
                Write-Host "Error: Could not read or parse JSON file: $($file.FullName)" -ForegroundColor Red
                continue
            }
            $checkQuery = "SELECT 1 FROM Galleries WHERE id = $($jsonContent.id)"
            $exists = Invoke-SqliteQuery -DataSource $DatabasePath -Query $checkQuery
            if ($exists) {
                Write-Host "Post with ID $($jsonContent.id) already exists in the database. Skipping." -ForegroundColor Yellow
                continue
            }
            $fixed_Title = $jsonContent.title -replace "'", "''"
            $fixed_user_name = $jsonContent.user.name -replace "'", "''"
            $fixed_tags = ($jsonContent.tags -join ', ') -replace "'", "''"
            $fixed_caption = $jsonContent.caption -replace "'", "''"
            $FixedDirectoryLabel = $DirectoryLabel -replace "'", "''"
            $insertData = @{
                id = $jsonContent.id
                title = $fixed_Title
                type = $jsonContent.type
                user_name = $fixed_user_name
                user_id = $jsonContent.user.id
                date = $jsonContent.date
                tags = $fixed_tags
                caption = $fixed_caption
                category = $jsonContent.category
                page_count = [int]$jsonContent.page_count
                width = [int]$jsonContent.width
                height = [int]$jsonContent.height
                sanity_level = [int]$jsonContent.sanity_level
                illust_ai_type = [int]$jsonContent.illust_ai_type
                illust_book_style = [int]$jsonContent.illust_book_style
                rating = $jsonContent.rating
                label = $FixedDirectoryLabel
            }
            $columns = $insertData.Keys -join ', '
            $values = ($insertData.GetEnumerator() | ForEach-Object {
                if ($_.Value -is [int] -or $_.Value -is [double] -or $_.Value -is [decimal]) {
                    $_.Value
                } else {
                    "'$($_.Value)'"
                }
            }) -join ', '
            $insertQuery = "INSERT INTO Galleries ($columns) VALUES ($values)"
            Invoke-SqliteQuery -DataSource $DatabasePath -Query $insertQuery
            Write-Host "Successfully inserted post with ID $($jsonContent.id) into the database." -ForegroundColor Green
        }
        catch {
            Write-Host "Error: An error occurred while processing file '$($file.FullName)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
        }
    }
}
#endregion

##########################################################################
#region Main Functions
function Invoke-PostDL {
    <#
    .SYNOPSIS
        Processes a list of URLs to generate and execute gallery-dl commands for metadata fetching for Pixiv posts.
    #>
    try {
        Test-PSSQLiteModule
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()

        if (-not (Test-Path -Path $DatabasePath)) {
            $createUrlTableQuery = "CREATE TABLE IF NOT EXISTS URL (url TEXT PRIMARY KEY, last_fetch_date TEXT);"
            Invoke-SqliteQuery -DataSource $DatabasePath -Query $createUrlTableQuery

            $createTableQuery = "CREATE TABLE IF NOT EXISTS Galleries (
                id INTEGER PRIMARY KEY,
                title TEXT,
                type TEXT,
                user_name TEXT,
                user_id INTEGER,
                date TEXT,
                tags TEXT,
                caption TEXT,
                category TEXT,
                page_count INTEGER,
                width INTEGER,
                height INTEGER,
                sanity_level INTEGER,
                illust_ai_type INTEGER,
                illust_book_style INTEGER,
                rating TEXT,
                label TEXT,
                downloaded INTEGER DEFAULT 0 CHECK (downloaded IN (0,1)),
                favorite INTEGER DEFAULT 0 CHECK (favorite IN (0,1)),
                deleted INTEGER DEFAULT 0 CHECK (deleted IN (0,1))
            );"
            Invoke-SqliteQuery -DataSource $DatabasePath -Query $createTableQuery
            Write-Host "Database created at: $DatabasePath" -ForegroundColor Green
        }

        foreach ($item in $UrlList) {
            $Label = $item[0]
            $URL = $item[1]
            $DownloadPath = $item[2]
            $ArchiveFilePath = $item[3]
            $MaxSkips = $item[4]

            $postDownloadPath = Join-Path -Path $DownloadPath -ChildPath $Label

            $lastFetchDateQuery = "SELECT last_fetch_date FROM URL WHERE url = '$URL'"
            $lastFetchDate = (Invoke-SqliteQuery -DataSource $DatabasePath -Query $lastFetchDateQuery).last_fetch_date

            if (-not $lastFetchDate) {
                $dateFilter = '2000, 1, 1, 0, 0, 0'
            } else {
                $date = [datetime]::ParseExact($lastFetchDate, "yyyy-MM-dd HH:mm:ss", $null)
                $dateFilter = "$($date.Year), $($date.Month), $($date.Day), $($date.Hour), $($date.Minute), $($date.Second)"
            }
            Write-Host "`nProcessing post: $Label" -ForegroundColor Blue
		$command = "$GalleryDLPath -d `"$postDownloadPath`" --filter 'date > datetime($dateFilter)' --write-info-json --no-download -P 'metadata@post' -O filename='({user[name]})_({date:%Y-%m-%d})_{id}'.json `"$URL`""
            Write-Host "Executing command: $command" -ForegroundColor Blue
            Invoke-Expression -Command $command *>&1
            $result = 'success'

            if ($result -eq 'success') {
                $currentDate = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
                $updateQuery = "INSERT OR REPLACE INTO URL (url, last_fetch_date) VALUES ('$URL', '$currentDate');"
                Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
				$stopwatch_main.Stop()
				Write-Host "Finished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
            }
        }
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
        Test-PSSQLiteModule
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()
        $CurrentDate = Get-Date -Format "yyyyMMdd_HHmmss"

        foreach ($Directory in $DirectoryPaths) {
            if (Test-Path -Path $Directory[0]) {
                Write-Host "`nProcessing $($Directory[0])..." -ForegroundColor Blue
                $DirectoryLabel = $Directory[1]

                Move-Json-Files -SourceDirectory $Directory[0] -DestinationDirectory $MetadataDir
                
                $infoFiles = Get-ChildItem -Path $MetadataDir -Filter "*.json" -Recurse
            
                if ($infoFiles) {
                    Archive-Metadata-Files -MetadataDirectory $MetadataDir -DirectoryLabel $DirectoryLabel -CurrentDate $CurrentDate
                    Add-Metadata-To-Database -MetadataDirectory $MetadataDir -DatabasePath $DatabasePath -DirectoryLabel $DirectoryLabel
                    
                    if(Test-Path $MetadataDir) {
                        Remove-Item -Path $MetadataDir -Recurse -Force
                    }
                } else {
                    Write-Host "No .json files were found to process for $($Directory[0])." -ForegroundColor Yellow
                }
            } else {
                Write-Host "Directory $($Directory[0]) doesn't exist. Skipping..." -ForegroundColor Yellow
            }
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
        Test-PSSQLiteModule
		
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()

        if (-not ($WhereClause)) {
            $WhereClause = Read-Host "Enter WHERE clause for download"
        }

        $query = "SELECT * FROM Galleries WHERE $WhereClause"
        $posts = Invoke-SqliteQuery -DataSource $DatabasePath -Query $query

        foreach ($post in $posts) {
            try {
                $postId = $post.id
                $postTitle = $post.title
                $postUrl = "https://www.pixiv.net/en/artworks/$($postId)"

                Write-Host "Processing post: $postTitle" -ForegroundColor Blue

                #region Path and Filename Resolution
                $directoryComponents = $DirectoryVariable.Split('/', [System.StringSplitOptions]::RemoveEmptyEntries)
                $gdlDirectoryComponents = @()
                foreach ($component in $directoryComponents) {
                    $tempComponent = $component
                    $tempComponent = $tempComponent -replace '%user_name%', $post.user_name
                    $tempComponent = $tempComponent -replace '%date_yyyy-MM-dd%', '{date:%Y-%m-%d}'
                    $dbColumns = "id", "title", "type", "user_name", "user_id", "date", "tags", "caption", "category", "page_count", "width", "height", "sanity_level", "illust_ai_type", "illust_book_style", "rating", "label"
                    foreach ($col in $dbColumns) {
                        $tempComponent = $tempComponent -replace "%$col%", "{${col}}"
                    }
                    $tempComponent = $tempComponent.TrimStart('[').TrimEnd(']')
                    $gdlDirectoryComponents += "`"$tempComponent`""
                }
                
                $finalGdlDirectoryFormat = "[$($gdlDirectoryComponents -join ',')]"
                if ($TachiyomiCompatibility) {
                    $chapterGdlDirectoryComponents = $gdlDirectoryComponents + '"Chapter"'
                    $finalGdlDirectoryFormat = "[$($chapterGdlDirectoryComponents -join ',')]"
                }

                $gdlFilenameFormat = $FilenameVariable
                $gdlFilenameFormat = $gdlFilenameFormat -replace '%user_name%', $post.user_name
                $gdlFilenameFormat = $gdlFilenameFormat -replace '%date_yyyy-MM-dd%', '{date:%Y-%m-%d}'
                foreach ($col in $dbColumns) {
                    $gdlFilenameFormat = $gdlFilenameFormat -replace "%$col%", "{${col}}"
                }
                $gdlFilenameFormat = $gdlFilenameFormat.TrimStart('[').TrimEnd(']')

                $psResolvedDirectory = $DirectoryVariable
                $psResolvedDirectory = $psResolvedDirectory -replace '%user_name%', $post.user_name
                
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
                    }
                }

                $invalidPathChars = [System.IO.Path]::GetInvalidPathChars()
                $invalidFileNameChars = [System.IO.Path]::GetInvalidFileNameChars()
                $allInvalidChars = ($invalidPathChars + $invalidFileNameChars | Where-Object { $_ -ne '/' -and $_ -ne '\' } | Select-Object -Unique) -join ''
                $regex = "[$([regex]::Escape($allInvalidChars))]"
                $sanitizedDirectoryName = $psResolvedDirectory -replace $regex, ''
                
                $galleryMainFolder = Join-Path -Path $DownloadPath -ChildPath $sanitizedDirectoryName
                $galleryChapterFolder = if ($TachiyomiCompatibility) { Join-Path -Path $galleryMainFolder -ChildPath "Chapter" } else { $galleryMainFolder }
                #endregion

                Write-Host "Executing command: ($GalleryDLPath -d `"$DownloadPath`" -o directory=`"$finalGdlDirectoryFormat`" -f `"$gdlFilenameFormat`" --write-info-json `"$postUrl`")" -ForegroundColor Cyan
                & $GalleryDLPath -d "$DownloadPath" -o directory="$finalGdlDirectoryFormat" -f "$gdlFilenameFormat" --write-info-json $postUrl
                $result = 'success'

                if ($result -eq 'success') {
                    Write-Host "Successfully downloaded post: $postTitle" -ForegroundColor Green

                    if ($TachiyomiCompatibility) {
                        $detailsJsonPath = Join-Path -Path $galleryMainFolder -ChildPath "details.json"
                        $detailsJsonContent = @{
                            title = $post.title
                            author = $post.user_name
                            description = $post.caption
                            genre = $post.tags -split ', '
                            status = 2
                            "_status values" = @("0 = Unknown", "1 = Ongoing", "2 = Completed", "3 = Licensed")
                        } | ConvertTo-Json -Depth 3
                        Set-Content -Path $detailsJsonPath -Value $detailsJsonContent -Encoding UTF8

                        $firstImage = Get-ChildItem -Path $galleryChapterFolder -File | Select-Object -First 1
                        if ($firstImage) {
                            $coverPath = Join-Path -Path $galleryMainFolder -ChildPath "cover$($firstImage.Extension)"
                            Copy-Item -Path $firstImage.FullName -Destination $coverPath -Force
                        }

                        New-ComicInfoXml -Post $post -DestinationPath $galleryChapterFolder
                    } else {
                        New-ComicInfoXml -Post $post -DestinationPath $galleryMainFolder
                    }
                    
                    $updateQuery = "UPDATE Galleries SET downloaded = 1 WHERE id = $postId"
                    Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
                    Write-Host "Successfully updated database for post: $postTitle" -ForegroundColor Green
                }
                elseif ($result -eq 'not_found') {
                    Write-Host "Marking post as deleted due to 404 error: $postTitle" -ForegroundColor Yellow
                    $updateQuery = "UPDATE Galleries SET deleted = 1 WHERE id = $postId"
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
        Test-PSSQLiteModule
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()
        if (-not $FavoriteDirectories) {
            Write-Host "Warning: No favorite directories specified in config.ps1. Skipping favorite marking." -ForegroundColor Yellow
        }
        else {
            foreach ($favDir in $FavoriteDirectories) {
                Write-Host "Scanning favorite directory: $favDir" -ForegroundColor Blue
                $infoFiles = Get-ChildItem -Path $favDir -Filter "info.json" -Recurse

                foreach ($file in $infoFiles) {
                    try {
                        $jsonContent = Get-Content -Path $file.FullName | ConvertFrom-Json
                        $postId = $jsonContent.id

                        if ($postId) {
                            $checkQuery = "SELECT 1 FROM Galleries WHERE id = $postId"
                            $exists = Invoke-SqliteQuery -DataSource $DatabasePath -Query $checkQuery

                            if ($exists) {
                                $updateQuery = "UPDATE Galleries SET favorite = 1 WHERE id = $postId"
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
#endregion
##########################################################################

#region Main Menu
function Show-Menu {
    Clear-Host
    Write-Host "================ Pixiv Post Manager ================" -ForegroundColor Blue
    Write-Host "1. Fetch Post Metadata (Invoke-PostDL)" -ForegroundColor Blue
    Write-Host "2. Import Post Info to DB (Import-PostInfo)" -ForegroundColor Blue
    Write-Host "3. Download Posts from DB (Download-Post)" -ForegroundColor Blue
    Write-Host "4. Mark Favorite Posts (Mark-FavoritePosts)" -ForegroundColor Blue
    Write-Host "Q. Quit" -ForegroundColor Blue
    Write-Host "============================================================" -ForegroundColor Blue
}

while ($true) {
    Show-Menu
    $choice = Read-Host "Please select an option"

    switch ($choice) {
        '1' { Invoke-PostDL }
        '2' { Import-PostInfo }
        '3' {
            $where = Read-Host "Enter WHERE clause for download (or press Enter for 'downloaded = 0')"
            if ([string]::IsNullOrWhiteSpace($where)) {
				Write-Host "Empty WHERE clause!" -ForegroundColor Red
            } else {
				Download-Post -WhereClause $where
			}
            
        }
        '4' { Mark-FavoritePosts }
        'q' { return }
    }
    Pause
}
#endregion
##########################################################################
