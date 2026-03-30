#>##########################################################################
[CmdletBinding()]
param (
    [string]$Function,
    [string]$Query
)
#region Configuration
. "$PSScriptRoot/(config) ExHentai.ps1"
. "$PSScriptRoot/Functions.ps1"

Create-Database-If-It-Doesnt-Exist -DatabasePath $DatabasePath -Site "ExHentai"
#Set the defaults for DB
$temp_query = "PRAGMA default_cache_size = $PRAGMA_default_cache_size;"
Invoke-SqliteQuery -DataSource $DatabasePath -Query $temp_query
$temp_query = "PRAGMA journal_mode = WAL;"
Invoke-SqliteQuery -DataSource $DatabasePath -Query $temp_query
$temp_query = "PRAGMA synchronous = NORMAL;"
Invoke-SqliteQuery -DataSource $DatabasePath -Query $temp_query

if (-not (Test-Path -Path $DownloadPath)) {
	New-Item -ItemType Directory -Path $DownloadPath -Force | Out-Null
}
# if (-not (Test-Path -Path $CookieFilePath)) {
	# New-Item -ItemType File -Path $CookieFilePath -Force | Out-Null
# }
if (-not (Test-Path -Path $DownloadArchivePath)) {
	New-Item -ItemType File -Path $DownloadArchivePath -Force | Out-Null
}
$AbsoluteDatabasePath = Resolve-Path -Path $DatabasePath
$AbsoluteDownloadPath = Resolve-Path -Path $DownloadPath
$AbsoluteConfigPath = Resolve-Path -Path $GalleryDlConfigLocation
# $AbsoluteCachePath = Resolve-Path -Path $CacheFilePath
$AbsoluteCookiePath = Resolve-Path -Path $CookieFilePath
$AbsoluteDownloadArchivePath = Resolve-Path -Path $DownloadArchivePath
#endregion
##########################################################################
#region Helper Functions
function New-ComicInfoXml {
    param(
        [Parameter(Mandatory=$true)]
        [psobject]$Gallery,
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
        $root.AppendChild($xml.CreateElement("Title")).InnerText = "Chapter"
        $root.AppendChild($xml.CreateElement("Series")).InnerText = $Gallery.title
        $summaryLines = @()
        if (-not [string]::IsNullOrWhiteSpace($Gallery.eh_category)) {
            $summaryLines += "Category: $($Gallery.eh_category)"
        }
        if (-not [string]::IsNullOrWhiteSpace($Gallery.parody)) {
            $summaryLines += "Parody: $($Gallery.parody)"
        }
        if (-not [string]::IsNullOrWhiteSpace($Gallery.characters)) {
            $summaryLines += "Characters: $($Gallery.characters)"
        }
        $summaryLines += "Pages: $($Gallery.filecount)"
        $summaryLines += "Language: $($Gallery.language)"
        $root.AppendChild($xml.CreateElement("Summary")).InnerText = $summaryLines -join "`n"
		
		$artists = $Gallery.artists
		
        $root.AppendChild($xml.CreateElement("Writer")).InnerText = $artists
        $root.AppendChild($xml.CreateElement("Penciller")).InnerText = $artists
        $root.AppendChild($xml.CreateElement("Translator")).InnerText = $Gallery.language
        
        $tags = $Gallery.tags
        if ($tags -is [string]) {
            $tags = $tags.Split(',') | ForEach-Object { $_.Trim() }
        }
        $cleanedTags = $tags | ForEach-Object { $_ -replace '^.+?[:：]', '' }
        $root.AppendChild($xml.CreateElement("Genre")).InnerText = ($cleanedTags -join ', ')

        $root.AppendChild($xml.CreateElement("Web")).InnerText = "https://exhentai.org/g/$($Gallery.gallery_id)/$($Gallery.token)/"
        
        $tyNamespace = "http://www.w3.org/2001/XMLSchema"
        $publishingStatus = $xml.CreateElement("ty", "PublishingStatusTachiyomi", $tyNamespace)
        $publishingStatus.InnerText = "Completed"
        $root.AppendChild($publishingStatus) | Out-Null

        $categories = $xml.CreateElement("ty", "Categories", $tyNamespace)
        $categories.InnerText = "exhentai"
        $root.AppendChild($categories) | Out-Null

        if (-not [string]::IsNullOrWhiteSpace($Gallery.date)) {
            $date = [datetime]::ParseExact($Gallery.date, "yyyy-MM-dd HH:mm:ss", $null)
            $root.AppendChild($xml.CreateElement("Day")).InnerText = $date.Day
            $root.AppendChild($xml.CreateElement("Month")).InnerText = $date.Month
            $root.AppendChild($xml.CreateElement("Year")).InnerText = $date.Year
        }

        $xml.Save($comicInfoPath)
        Write-Host "Successfully created ComicInfo.xml for gallery: $($Gallery.title)" -ForegroundColor Green
    }
    catch {
        Write-Host "Error: An error occurred in New-ComicInfoXml for gallery '$($Gallery.title)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
##########################################################################
function New-DetailsJson {
    param(
        [Parameter(Mandatory=$true)]
        [psobject]$Gallery,
        [Parameter(Mandatory=$true)]
        [string]$GalleryMainFolder,
        [Parameter(Mandatory=$true)]
        [string]$GalleryChapterFolder # Needed for cover image logic
    )

    try {
        $detailsJsonPath = Join-Path -Path $GalleryMainFolder -ChildPath "details.json"
        
        $descriptionLines = @()
        if (-not [string]::IsNullOrWhiteSpace($Gallery.eh_category)) {
            $descriptionLines += "Category: $($Gallery.eh_category)"
        }
        if (-not [string]::IsNullOrWhiteSpace($Gallery.parody)) {
            $descriptionLines += "Parody: $($Gallery.parody)"
        }
        if (-not [string]::IsNullOrWhiteSpace($Gallery.characters)) {
            $descriptionLines += "Characters: $($Gallery.characters)"
        }
        $descriptionLines += "Pages: $($Gallery.filecount)"
        $descriptionLines += "Language: $($Gallery.language)"
        $description = $descriptionLines -join "`n"

        $artists = $Gallery.artists

        $tags = $Gallery.tags
        if ($tags -is [string]) {
            $tags = $tags.Split(',') | ForEach-Object { $_.Trim() }
        }
        $cleanedTags = $tags | ForEach-Object { $_ -replace '^.+?[:：]', '' }

        $genreArray = @(
            ($cleanedTags -split ', ' | Where-Object { $_ -ne '' })
            if (-not [string]::IsNullOrWhiteSpace($Gallery.parody)) { $Gallery.parody }
            if (-not [string]::IsNullOrWhiteSpace($Gallery.characters)) { $Gallery.characters }
        ) | Where-Object { $_ -ne '' } # Filter out empty strings
        
        $detailsJsonContent = @{
            title = $Gallery.title
            artist = $artists
            description = $description
            genre = ($genreArray -join ', ')
            status = "2"
            "_status values" = @("0 = Unknown", "1 = Ongoing", "2 = Completed", "3 = Licensed")
        } | ConvertTo-Json -Depth 3
        [System.IO.File]::WriteAllText($detailsJsonPath, $detailsJsonContent, [System.Text.UTF8Encoding]::new($false))

        Write-Host "Successfully created details.json for gallery: $($Gallery.title)" -ForegroundColor Green
    }
    catch {
        Write-Host "Error: An error occurred in New-DetailsJson for gallery '$($Gallery.title)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
##########################################################################
function Archive-Metadata-Files {
    param (
        [string]$MetadataDirectory,
        [string]$DirectoryLabel,
        [string]$CurrentDate
    )
    $archiveName = "ExHentai_Metadata_($($DirectoryLabel))_$($CurrentDate).7z"
	
    if (-not (Test-Path -Path $MetadataArchiveFolder)) {
        New-Item -Path $MetadataArchiveFolder -ItemType Directory -Force | Out-Null
    }
    $archivePathName = Join-Path $MetadataArchiveFolder $archiveName
    if ((Get-ChildItem -Path $MetadataDirectory -ErrorAction SilentlyContinue).Count -gt 0) {
        if (Get-Command 7z -ErrorAction SilentlyContinue) {
            Write-Host "Archiving metadata files to $archiveName..." -ForegroundColor Cyan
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
function Process-ExHentaiTag {
    param(
        [Parameter(Mandatory=$true)]
        [string]$Tag
    )
    $processedTag = $Tag.Trim()

    # Handle gender tags
    if ($processedTag.StartsWith("female:", [System.StringComparison]::OrdinalIgnoreCase)) {
        return ($processedTag -replace "^female:", "") + " ♀"
    } elseif ($processedTag.StartsWith("male:", [System.StringComparison]::OrdinalIgnoreCase)) {
        return ($processedTag -replace "^male:", "") + " ♂"
    }
    
    # Handle other prefixes
    if ($processedTag.StartsWith("mixed:", [System.StringComparison]::OrdinalIgnoreCase)) {
        return $processedTag -replace "^mixed:", ""
    } elseif ($processedTag.StartsWith("other:", [System.StringComparison]::OrdinalIgnoreCase)) {
        return $processedTag -replace "^other:", ""
    }

    return $processedTag
}
##########################################################################
function Add-Metadata-To-Database {
    param (
        [string]$MetadataDirectory,
        [string]$DatabasePath,
        [string]$DirectoryLabel
    )
    Write-Host "Preparing galleries for database insertion..." -ForegroundColor Cyan
    $infoFiles = Get-ChildItem -Path $MetadataDirectory -Filter "*.json" -Recurse
    $insertQueries = @()

    foreach ($file in $infoFiles) {
        try {
            $jsonContent = Get-Content -LiteralPath $file.FullName | ConvertFrom-Json
            if ($null -eq $jsonContent) {
                Write-Host "Error: Could not read or parse JSON file: $($file.FullName)" -ForegroundColor Red
                continue
            }
            $checkQuery = "SELECT 1 FROM Galleries WHERE gallery_id = $($jsonContent.gid)"
            $exists = Invoke-SqliteQuery -DataSource $DatabasePath -Query $checkQuery
            if ($exists) {
                Write-Host "(Skip) Gallery ID $($jsonContent.gid) already exists in the database." -ForegroundColor Yellow
                continue
            }
            
            $ai_generated = 0
            if (($jsonContent.title -match '\[AI Generated\]') -or ($jsonContent.tags -contains 'misc:ai generated')) {
                $ai_generated = 1
            }

            $sanitized_title = $jsonContent.title -replace '\[.*?\]', '' -replace '\(.*?\)', '' -replace "'", "''"
            $fixed_TitleJPN = $jsonContent.title_jpn -replace "'", "''"
			
            $group_name = ($jsonContent.tags | Where-Object { $_ -like 'group:*' } | ForEach-Object { ($_ -split ':', 2)[1] }) -join ', '
            $fixed_group_name = $group_name -replace "'", "''"
			
            $artists = ($jsonContent.tags | Where-Object { $_ -like 'artist:*' } | ForEach-Object { ($_ -split ':', 2)[1] }) -join ', '
            $fixed_artists = $artists -replace "'", "''"
            
            $parody = ($jsonContent.tags | Where-Object { $_ -like 'parody:*' } | ForEach-Object { ($_ -split ':', 2)[1] }) -join ', '
            $fixed_parody = $parody -replace "'", "''"

            $characters = ($jsonContent.tags | Where-Object { $_ -like 'character:*' } | ForEach-Object { ($_ -split ':', 2)[1] }) -join ', '
            $fixed_characters = $characters -replace "'", "''"

            $fixed_tags = ($jsonContent.tags | Where-Object {$_ -notlike 'artist:*' -and $_ -notlike 'language:*' -and $_ -notlike 'parody:*' -and $_ -notlike 'character:*'} | ForEach-Object { Process-ExHentaiTag $_ } | ForEach-Object { $_ -replace "'", "''" }) -join ', '
			
            $insertData = @{
                gallery_id = $jsonContent.gid
                token = $jsonContent.token
                title = $sanitized_title.Trim()
                title_jpn = $fixed_TitleJPN.Trim()
                eh_category = $jsonContent.eh_category
                uploader = $jsonContent.uploader
                group_name = $fixed_group_name
                artists = $fixed_artists
                parody = $fixed_parody
                characters = $fixed_characters
                post_date = $jsonContent.date
                language = $jsonContent.language
                lang = $jsonContent.lang
                filesize = $jsonContent.filesize
                filecount = [int]$jsonContent.filecount
                tags = $fixed_tags
                ai_generated = [int]$ai_generated
                label = $DirectoryLabel
            }
            $columns = $insertData.Keys -join ', '
            $values = ($insertData.GetEnumerator() | ForEach-Object {
                if ($_.Value -is [int] -or $_.Value -is [double] -or $_.Value -is [decimal]) {
                    $_.Value
                } else {
                    "'$($_.Value)'"
                }
            }) -join ', '
            $insertQueries += "INSERT INTO Galleries ($columns) VALUES ($values);"
            Write-Host "Found new gallery with ID $($jsonContent.gid)..." -ForegroundColor Green
        }
        catch {
            Write-Host "Error: An error occurred while processing file '$($file.FullName)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
        }
    }

    if ($insertQueries.Count -gt 0) {
        Write-Host "Executing transaction to insert $($insertQueries.Count) galleries..." -ForegroundColor Cyan
        $transactionQuery = "BEGIN TRANSACTION;`n" + ($insertQueries -join "`n") + "`nCOMMIT;"
        Invoke-SqliteQuery -DataSource $DatabasePath -Query $transactionQuery
        Write-Host "Successfully inserted $($insertQueries.Count) new galleries into the database." -ForegroundColor Green
    } else {
        Write-Host "No new galleries to insert into the database." -ForegroundColor Yellow
    }
}
##########################################################################
function Create-Database-If-It-Doesnt-Exist {
	if (-not (Test-Path -Path $AbsoluteDatabasePath)) {
	}
}
##########################################################################
#endregion
##########################################################################
#region MainFunctions
##########################################################################
function Invoke-GalleryDL {
    <#
    .SYNOPSIS
        Processes a list of URLs to generate and execute gallery-dl commands for metadata fetching.
    #>
    try {
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()
		
        foreach ($item in $UrlList) {
            $Label = $item[0] -replace "'", ""
            $URL = $item[1]
			$OriginalURL = $URL	#fix for URL being modified if a json exists in metadata folder
            # Use the global $DownloadPath from (config) ExHentai.ps1
##########################################################################
            Write-Host "`nFetching $Label ($($URL))..." -ForegroundColor Cyan

            $lastFetchDateQuery = "SELECT last_fetch_date FROM URL WHERE url = '$URL'"
            $lastFetchDate = (Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $lastFetchDateQuery).last_fetch_date

            if (-not $lastFetchDate) {
                Write-Host "No last_fetch_date found in database for $Label. Starting from scratch." -ForegroundColor Yellow
                $dateFilter = '2000, 1, 1, 0, 0, 0'
            } else {
                $date = [datetime]::ParseExact($lastFetchDate, "yyyy-MM-dd HH:mm:ss", $null)
                $dateFilter = "$($date.Year), $($date.Month), $($date.Day), $($date.Hour), $($date.Minute), $($date.Second)"

                # Check if enough time has passed since last fetch
                $timeSinceLastFetch = (New-TimeSpan -Start $date -End (Get-Date)).TotalSeconds
                if ($timeSinceLastFetch -lt $GalleryDLMetadataCooldownSeconds) {
                    Write-Host "Skipping $Label ($URL). Last fetch was $($timeSinceLastFetch) seconds ago, which is less than the $($GalleryDLMetadataCooldownSeconds) second cooldown." -ForegroundColor Yellow
                    continue # Skip to the next item in the UrlList
                } else {
					Write-Host "Filtering from date: $date." -ForegroundColor Cyan
				}
            }
##########################################################################
			$MetadataTempPath = Join-Path -Path $AbsoluteDownloadPath -ChildPath (Join-Path "MetadataTemp" $Label)
			if (Test-Path -Path $MetadataTempPath) {
				$jsonFiles = Get-ChildItem -Path $MetadataTempPath -Filter "*.json" -File
				if ($jsonFiles) {
					$minGid = $null
					foreach ($file in $jsonFiles) {
						if ($file.BaseName -match '\((\d+)\)') {
							$gid = [int]$Matches[1]
							if ($null -eq $minGid -or $gid -lt $minGid) {
								$minGid = $gid
							}
						}
					}
					if ($null -ne $minGid) {
						$URL += "&next=$minGid"
						$dateFilter = '2000, 1, 1, 0, 0, 0'		#fix bug with date when resuming from gallery ID
						Write-Host "Resuming from gallery ID: $minGid" -ForegroundColor Green
					}
				}
			#if directory doesn't exist, create it
			} else {
				New-Item -Path $MetadataTempPath -ItemType Directory -Force | Out-Null
			}
##########################################################################
            $command = "$GalleryDLPath --config `"$AbsoluteConfigPath`" -o extractor.exhentai.cookies=`"$AbsoluteCookiePath`" -d `"$AbsoluteDownloadPath`" -o directory='[""MetadataTemp"", ""$Label""]' --post-filter 'datetime($dateFilter) <= date or terminate()' -P 'metadata@post' -O 'filename=({gid}) {title[:$MaxTitleCharacters]}.json' -O exclude='[`"frames`"]' "
			
            if ($GalleryDLVerbose) {
                $command += "--verbose "
            }
            $command += "--no-download --range 0 `"$URL`""
			
            # Write-Host "Executing command: $command" -ForegroundColor Cyan
            $currentDate = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
            # Invoke-Expression -Command $command *>&1
			$stopwatch_2 = [System.Diagnostics.Stopwatch]::StartNew()
            Invoke-Expression -Command $command
##########################################################################
            $result = Handle-GalleryDlExitCode -ExitCode $LASTEXITCODE
            if ($result -eq 'success') {
                $updateQuery = "INSERT OR REPLACE INTO URL (url, last_fetch_date) VALUES ('$OriginalURL', '$currentDate');"
                Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $updateQuery
				$stopwatch_2.Stop()
				Write-Host "Finished in $($stopwatch_2.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
            } else {
				Write-Host "Gallery-DL error: $($result)." -ForegroundColor Red
				$stopwatch_2.Stop()
			}
        }
		$stopwatch_main.Stop()
		Write-Host "`n(Total) Finished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
##########################################################################
    } catch {
        Write-Host "Error: An unexpected error occurred in Invoke-GalleryDL (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
##########################################################################
function Import-GalleryInfo {
    <#
    .SYNOPSIS
        Imports gallery metadata from info.json files into a SQLite database.
    #>
    try {
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()
		
        $CurrentDate = Get-Date -Format "yyyyMMdd_HHmmss"

		$MetadataBaseDir = Join-Path -Path "$AbsoluteDownloadPath" -ChildPath "MetadataTemp"
##########################################################################
        if (Test-Path -Path $MetadataBaseDir) {
            $labelDirs = Get-ChildItem -Path $MetadataBaseDir -Directory

            if ($labelDirs) {
                foreach ($labelDir in $labelDirs) {
                    $MetadataDir = $labelDir.FullName
                    $DirectoryLabel = $labelDir.Name
                    Write-Host "`nProcessing metadata in directory: $MetadataDir (Label: $DirectoryLabel)..." -ForegroundColor Cyan
                    
                    $infoFiles = Get-ChildItem -Path $MetadataDir -Filter "*.json" -Recurse
##########################################################################
                    if ($infoFiles) {
						if ($MetadataArchive) {
							Archive-Metadata-Files -MetadataDirectory $MetadataDir -DirectoryLabel $DirectoryLabel -CurrentDate $CurrentDate
						}
                        Add-Metadata-To-Database -MetadataDirectory $MetadataDir -DatabasePath $AbsoluteDatabasePath -DirectoryLabel $DirectoryLabel
                    } else {
                        Write-Host "No .json files were found to process in $MetadataDir." -ForegroundColor Yellow
                    }
##########################################################################
                }
                if ($MetadataDeletion) {
					Remove-Item -Path $MetadataBaseDir -Recurse -Force | Out-Null
                    # Write-Host "Removed processed directory: $MetadataDir" -ForegroundColor Green
                }
            } else {
                Remove-Item -Path $MetadataBaseDir -Recurse -Force | Out-Null
                Write-Host "No label-specific subdirectories found in $MetadataBaseDir. Skipping metadata import." -ForegroundColor Yellow
            }
##########################################################################
        } else {
            Write-Host "Base metadata directory $MetadataBaseDir doesn't exist. Skipping..." -ForegroundColor Yellow
        }

		$stopwatch_main.Stop()
		Write-Host "Finished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
    }
    catch {
        Write-Host "Error: An unexpected error occurred in Import-GalleryInfo (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
##########################################################################
function Download-Gallery {
    <#
    .SYNOPSIS
        Downloads galleries and creates ComicInfo.xml files based on a SQLite database.
    #>
    param (
        [string]$WhereClause
    )
    try {
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()
		
        if (-not ($WhereClause)) {
			Write-Host "Available columns for query: gallery_id [int], token [string], title [string], title_jpn [string], eh_category [string], uploader [string], group_name [string], artists [string], parody [string], characters [string], post_date [string], language [string], lang [string], filesize [int], filecount [int], tags [string], label [string], downloaded [int|0/1], favorite [int|0/1], deleted [int|0/1], ai_generated [int|0/1], duplicate_or_language_preference [int|0/1]" -ForegroundColor Green
			
            $WhereClause = Read-Host "Enter WHERE clause for download"
        }

        $query = "SELECT * FROM Galleries WHERE $WhereClause"
        $galleries = Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $query
##########################################################################
		if ($galleries.Count -gt 0) {
			Write-Host "`nFound $($galleries.Count) galleries..." -ForegroundColor Cyan
			
			foreach ($gallery in $galleries) {
				try {
					$galleryId = $gallery.gallery_id
					$galleryToken = $gallery.token
					$galleryTitle = $gallery.title
					$galleryUrl = "https://exhentai.org/g/$($galleryId)/$($galleryToken)/"
	
					Write-Host "`nProcessing gallery: $galleryTitle" -ForegroundColor Cyan
##########################################################################
					#region Path and Filename Resolution
					$sanitizedDirectoryName = Resolve-Directory-Name -SiteName "ExHentai" -SQLObject $gallery
					$gdlFilenameFormat = Resolve-Filename -SiteName "ExHentai" -SQLObject $gallery
					$gdlMetadataFilenameFormat = Resolve-Metadata-Filename -SiteName "ExHentai" -SQLObject $gallery
	
					$galleryMainFolder = Join-Path -Path $AbsoluteDownloadPath -ChildPath $sanitizedDirectoryName
					$galleryChapterFolder = if ($TachiyomiCompatibility) { Join-Path -Path $galleryMainFolder -ChildPath "Chapter" } else { $galleryMainFolder }
					#endregion
##########################################################################
					$gdlArgs = @(
						"--config", $AbsoluteConfigPath,
						# "-o", "cache.file=$AbsoluteCachePath",
						"-o", "extractor.exhentai.cookies=$AbsoluteCookiePath",
						"-d", $galleryChapterFolder,
						"-f", $gdlFilenameFormat,
						"-o", "directory=."
					)
					
					# if ($CreateMetadataJson) {
						# $gdlArgs += "--write-info-json"
						$gdlArgs += "-P", "metadata@post"
						$gdlArgs += "-O", "filename=$gdlMetadataFilenameFormat"
						$gdlArgs += "-O", "exclude='[`"frames`"]'"
					# }
					
					if ($UseArchiveForDownloads) {
						$gdlArgs += "--download-archive", "$AbsoluteDownloadArchivePath"
					}
					
					if ($GalleryDLVerbose) {
						$gdlArgs += "--verbose"
					}
					
					$gdlArgs += $galleryUrl
	
					$stopwatch_2 = [System.Diagnostics.Stopwatch]::StartNew()
					# Write-Host "Executing command: $GalleryDLPath $($gdlArgs -join ' ')" -ForegroundColor Cyan
					& $GalleryDLPath $gdlArgs
					$result = Handle-GalleryDlExitCode -ExitCode $LASTEXITCODE
##########################################################################
					if ($result -eq 'success') {
						Write-Host "Successfully downloaded gallery: $galleryTitle" -ForegroundColor Green
	
						if ($TachiyomiCompatibility) {
							New-DetailsJson -Gallery $gallery -GalleryMainFolder $galleryMainFolder -GalleryChapterFolder $galleryChapterFolder
							New-ComicInfoXml -Gallery $gallery -DestinationPath $galleryChapterFolder
							
							# Get the first image file in the folder and set it as cover
							$firstImage = Get-ChildItem -LiteralPath  $GalleryChapterFolder -Recurse -File |
								Where-Object { $_.Extension -match '\.(jpg|jpeg|png|gif|webp|avif|jxl)$' } |
								Select-Object -First 1
							if ($firstImage) {
								$coverPath = Join-Path -Path $galleryMainFolder -ChildPath "cover$($firstImage.Extension)"
								Copy-Item -LiteralPath $firstImage.FullName -Destination $coverPath -Force
								$CoverName = "cover$($firstImage.Extension)"
								Write-Host "Created $CoverName." -ForegroundColor Green
							} else {
								Write-Host "Found no image in $GalleryChapterFolder to create a cover with" -ForegroundColor Yellow
							}
						}

						$updateQuery = "UPDATE Galleries SET downloaded = 1 WHERE gallery_id = $galleryId"
						Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $updateQuery
						Write-Host "Successfully updated database for gallery: $galleryTitle" -ForegroundColor Green
						
						$stopwatch_2.Stop()
						Write-Host "Finished in $($stopwatch_2.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
##########################################################################
					} elseif ($result -eq 'not_found') {
						Write-Host "Marking gallery as deleted due to 404 error: $galleryTitle" -ForegroundColor Yellow
						$updateQuery = "UPDATE Galleries SET deleted = 1 WHERE gallery_id = $galleryId"
						Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $updateQuery
						$stopwatch_2.Stop()
##########################################################################
					} else {
						Write-Host "Skipping $galleryTitle due to previous errors." -ForegroundColor Yellow
						$stopwatch_2.Stop()
					}
##########################################################################
				} catch {
					Write-Host "Error: An error occurred while processing gallery '$($gallery.title)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
				}
			}
##########################################################################
        } else {
			Write-Host "Found 0 results." -ForegroundColor Red
		}
##########################################################################
		$stopwatch_main.Stop()
		Write-Host "`n(Total) Finished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
    } catch {
        Write-Host "Error: An unexpected error occurred in Download-Gallery (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
##########################################################################
function Mark-Favorites {
    <#
    .SYNOPSIS
        Scans specified directories for galleries and marks them as favorites in the SQLite database.
    #>
    try {
		$stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()
        if (-not $FavoriteDirectories) {
            Write-Host "Warning: No favorite directories specified in config.ps1. Skipping favorite marking." -ForegroundColor Yellow
        }
        else {
            foreach ($favDir in $FavoriteDirectories) {
                Write-Host "Scanning favorite directory: $favDir" -ForegroundColor Cyan
                $infoFiles = Get-ChildItem -Path $favDir -Filter "*.json" -Recurse | Where-Object { $_.Name -ne "details.json" }

                foreach ($file in $infoFiles) {
                    try {
                        $jsonContent = Get-Content -LiteralPath $file.FullName | ConvertFrom-Json
                        $galleryId = $jsonContent.gid

                        if ($galleryId) {
                            $checkQuery = "SELECT 1 FROM Galleries WHERE gallery_id = $galleryId"
                            $exists = Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $checkQuery

                            if ($exists) {
                                $updateQuery = "UPDATE Galleries SET favorite = 1 WHERE gallery_id = $galleryId"
                                Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $updateQuery
                                Write-Host "Gallery with ID $galleryId marked as favorite." -ForegroundColor Green
                            }
                            else {
                                Write-Host "Warning: Gallery with ID $galleryId found in favorite directory but not in database. Skipping." -ForegroundColor Yellow
                            }
                        }
                        else {
                            Write-Host "Warning: .json file in '$($file.DirectoryName)' does not contain a gallery ID. Skipping." -ForegroundColor Yellow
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
        Write-Host "Error: An unexpected error occurred in Mark-Favorites (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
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
		
		Write-Host "Available columns for search: gallery_id [int], token [string], title [string], title_jpn [string], eh_category [string], uploader [string], group_name [string], artists [string], parody [string], characters [string], post_date [string], language [string], lang [string], filesize [int], filecount [int], tags [string], label [string], downloaded [int|0/1], favorite [int|0/1], deleted [int|0/1], ai_generated [int|0/1], duplicate_or_language_preference [int|0/1]" -ForegroundColor Green
		
        if (!($WhereClause)) {
		    $whereClause = Read-Host "Enter WHERE clause to search the database (e.g., language = 'Japanese' AND filecount > 50)"
        }
		if ([string]::IsNullOrWhiteSpace($whereClause)) {
		    Write-Host "Empty WHERE clause. Aborting search." -ForegroundColor Yellow
		    return
		}
		
		$query = "SELECT * FROM Galleries WHERE $whereClause"
		Write-Host "Executing query: $query" -ForegroundColor Cyan
		$results = Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $query
		
		if ($results) {
		    Write-Host "`n--- Found $($results.Count) results ---" -ForegroundColor Green
		    # $results | Format-Table -AutoSize
		
		    # Example of more detailed display for gallery-like results
		    if ($results[0] -is [psobject] -and $results[0].PSObject.Properties.Name -contains "gallery_id") {
		        Write-Host "`n--- Detailed Gallery Results ---" -ForegroundColor Green
		        foreach ($gallery in $results) {
		            # Write-Host "Gallery ID: $($gallery.gallery_id)"
		            # Write-Host "Title: $($gallery.title)"
		            # Write-Host "Uploader: $($gallery.uploader)"
		            # Write-Host "Artist(s): $($gallery.artists)"
		            # Write-Host "Parody: $($gallery.parody)"
		            # Write-Host "Characters: $($gallery.characters)"
		            # Write-Host "Tags: $($gallery.tags)"
		            # Write-Host "Language: $($gallery.language)"
		            # Write-Host "Pages: $($gallery.filecount)"
		            # Write-Host "Size: $(Convert-BytesToReadableSize -Bytes $gallery.filesize)"
		            # Write-Host "Post Date: $($gallery.post_date)"
		            # Write-Host "--------------------------------"
					
					Write-Color "Gallery ID: ", "$($gallery.gallery_id)" -Color Green, White
					Write-Color "Title: ", "$($gallery.title)" -Color Green, White
					# Write-Color "Uploader: ", "$($gallery.uploader)" -Color Green, White
					if (![string]::IsNullOrEmpty($gallery.group_name)) {
						Write-Color "Group(s): ", "$($gallery.group_name)" -Color Green, White
					}
					if (![string]::IsNullOrEmpty($gallery.artists)) {
						Write-Color "Artist(s): ", "$($gallery.artists)" -Color Green, White
					}
					if (![string]::IsNullOrEmpty($gallery.parody)) {
						Write-Color "Parody: ", "$($gallery.parody)" -Color Green, White
					}
					if (![string]::IsNullOrEmpty($gallery.characters)) {
						Write-Color "Character(s): ", "$($gallery.characters)" -Color Green, White
					}
					Write-Color "Tags: ", "$($gallery.tags)" -Color Green, White
					Write-Color "Language: ", "$($gallery.language)" -Color Green, White
					Write-Color "Post Date: ", "$($gallery.post_date)" -Color Green, White
					Write-Color "Type: ", "$($gallery.eh_category)" -Color Green, White
					Write-Color "Pages: ", "$($gallery.filecount)" -Color Green, White
					Write-Color "Size: ", "$(Convert-BytesToReadableSize -Bytes $gallery.filesize)" -Color Green, White
					Write-Color "Downloaded: ", ($gallery.downloaded -eq 0 ? "No" : "Yes") -Color Green, White
					Write-Color "Favorite: ", ($gallery.favorite -eq 0 ? "No" : "Yes") -Color Green, White
					Write-Color "Deleted: ", ($gallery.deleted -eq 0 ? "No" : "Yes") -Color Green, White
					Write-Color "Duplicate: ", ($gallery.duplicate_or_language_preference -eq 0 ? "No" : "Yes") -Color Green, White
                    Write-Host "--------------------------------------------------" -ForegroundColor Green
		        }
		    }
##########################################################################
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
##########################################################################
function Mark-DuplicateGalleries {
    <#
    .SYNOPSIS
        Marks duplicate galleries as downloaded based on language preferences and 'decensored' status.
    #>
    try {
        $stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()

        # 1. Get language preferences
        $preferredLanguages = $LanguageChoice.Split(',').Trim()

        # 2. Read all non-deleted, duplicate_or_language_preference = 0 galleries
        $query = "SELECT * FROM Galleries WHERE duplicate_or_language_preference = 0 AND deleted = 0"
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
            $_ | Add-Member -MemberType NoteProperty -Name 'CompositeKey' -Value "$($normalizedTitle)::$($_.artists)" -Force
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
                    [int]$_.filecount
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
				Write-Host "  Keeping: $($galleryToKeep.title) (ID: $($galleryToKeep.gallery_id)) (language: $($galleryToKeep.language)) (pages: $($galleryToKeep.filecount)) (date: $($galleryToKeep.post_date)) (Decensored: $decensored)" -ForegroundColor Green
			}

            $duplicates = $sortedGroup | Where-Object { $_.gallery_id -ne $galleryToKeep.gallery_id }
            
            foreach($dup in $duplicates){
				#check if decensored
				$decensored = if ($dup.title -like '*decensored*') { $true } else { $false }
				if (-not $DuplicateSupressOutput) {
					Write-Host "  Marking as duplicate_or_language_preference: $($dup.title) (ID: $($dup.gallery_id)) (language: $($dup.language)) (pages: $($dup.filecount))  (date: $($dup.post_date)) (Decensored: $decensored)" -ForegroundColor Yellow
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
##########################################################################
#endregion
##########################################################################
#region Main Menu
function Show-Menu {
    # Clear-Host
    Write-Host "`n============== Gallery-DL ExHentai Manager ==============" -ForegroundColor Green
	Write-Color "1. ", "Fetch Gallery Metadata" -Color Green, Green
	Write-Color "2. ", "Import Gallery Info to DB" -Color Green, Green
	Write-Color "3. ", "Download Galleries by SQL Query" -Color Green, Green
	Write-Color "4. ", "Search Database by SQL Query" -Color Green, Green
	Write-Color "5. ", "Mark Favorites" -Color Green, Green
	Write-Color "6. ", "Mark Duplicates" -Color Green, Green
	Write-Color "7. ", "Rename Downloaded Galleries" -Color Green, Green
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
	Start-Transcript -Path "$PSScriptRoot/logs/ExHentai_$($CurrentDate).log" -Append
    switch ($Function) {
        'Invoke-GalleryDL' { Invoke-GalleryDL }
        'Import-GalleryInfo' { Import-GalleryInfo }
        'Download-Gallery' {
            if ([string]::IsNullOrWhiteSpace($Query)) {
                Write-Host "The -Query parameter is required for the Download-Gallery function." -ForegroundColor Red
            } else {
                Download-Gallery -WhereClause $Query
            }
        }
        'Search-Database' { 
            if ([string]::IsNullOrWhiteSpace($Query)) {
                Write-Host "The -Query parameter is required for the Search-Database function." -ForegroundColor Red
            } else {
                Search-Database -WhereClause $Query
            }
        }
        'Mark-Favorites' { Mark-Favorites }
        'Mark-DuplicateGalleries' { Mark-DuplicateGalleries }
        'Rename-Items' { Rename-Items -SiteName "ExHentai" }
        default { Write-Host "Invalid function name: $Function" -ForegroundColor Red }
    }
	Stop-Transcript
    [console]::beep()
    # Pause
##########################################################################
} else {
    while ($true -and -not $Function) {
        Show-Menu
        $choice = Read-Host "Please select an option"

		# Start logging
		$CurrentDate = Get-Date -Format "yyyyMMdd_HHmmss"
		Start-Transcript -Path "$PSScriptRoot/logs/ExHentai_$($CurrentDate).log" -Append
        switch ($choice) {
            '1' { Invoke-GalleryDL }
            '2' { Import-GalleryInfo }
            '3' {
                Download-Gallery
            }
            '4' { Search-Database }
            '5' { Mark-Favorites }
            '6' { Mark-DuplicateGalleries }
            '7' { Rename-Items -SiteName "ExHentai" }
            'q' { return }
        }
		Stop-Transcript
        [console]::beep()
        # Pause
    }
}
#endregion
##########################################################################


