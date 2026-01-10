<#
.SYNOPSIS
    A consolidated script for managing gallery downloads from Hitomi.la.

.DESCRIPTION
    This script provides a centralized set of tools for fetching gallery metadata, importing it into a SQLite database,
    downloading galleries, and marking favorites. It is a merger of the original separate scripts into a single,
    menu-driven utility.

.NOTES
    Author: Gemini
    Date: 2025-12-08
#>
[CmdletBinding()]
param (
    [string]$Function,
    [string]$Query
)
##########################################################################
#region Configuration
. "$PSScriptRoot/(config) Hitomi.ps1"
. "$PSScriptRoot/Functions.ps1"

Create-Database-If-It-Doesnt-Exist -DatabasePath $DatabasePath -Site "Hitomi"

if (-not (Test-Path -Path $DownloadPath)) {
	New-Item -ItemType Directory -Path $DownloadPath -Force | Out-Null
}
if (-not (Test-Path -Path $DownloadArchivePath)) {
	New-Item -ItemType File -Path $DownloadArchivePath -Force | Out-Null
}
$AbsoluteDatabasePath = Resolve-Path -Path $DatabasePath
$AbsoluteDownloadPath = Resolve-Path -Path $DownloadPath
$AbsoluteConfigPath = Resolve-Path -Path $GalleryDlConfigLocation
# $AbsoluteCachePath = Resolve-Path -Path $CacheFilePath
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
        if (-not [string]::IsNullOrWhiteSpace($Gallery.parody)) {
            $summaryLines += "Parody: $($Gallery.parody)"
        }
        if (-not [string]::IsNullOrWhiteSpace($Gallery.characters)) {
            $summaryLines += "Characters: $($Gallery.characters)"
        }
        $summaryLines += "Type: $($Gallery.type)"
        $summaryLines += "Pages: $($Gallery.count)"
        $summaryLines += "Language: $($Gallery.language)"
        $root.AppendChild($xml.CreateElement("Summary")).InnerText = $summaryLines -join "`n"
        $root.AppendChild($xml.CreateElement("Writer")).InnerText = $Gallery.artist
        $root.AppendChild($xml.CreateElement("Penciller")).InnerText = $Gallery.artist
        $root.AppendChild($xml.CreateElement("Translator")).InnerText = $Gallery.language
        $root.AppendChild($xml.CreateElement("Genre")).InnerText = $Gallery.tags
        $root.AppendChild($xml.CreateElement("Web")).InnerText = "https://hitomi.la/galleries/$($Gallery.gallery_id).html"
        
        $tyNamespace = "http://www.w3.org/2001/XMLSchema"
        $publishingStatus = $xml.CreateElement("ty", "PublishingStatusTachiyomi", $tyNamespace)
        $publishingStatus.InnerText = "Completed"
        $root.AppendChild($publishingStatus) | Out-Null

        $categories = $xml.CreateElement("ty", "Categories", $tyNamespace)
        $categories.InnerText = "hitomi"
        $root.AppendChild($categories) | Out-Null

        $date = [datetime]::ParseExact($Gallery.post_date, "yyyy-MM-dd HH:mm:ss", $null)
        $root.AppendChild($xml.CreateElement("Day")).InnerText = $date.Day
        $root.AppendChild($xml.CreateElement("Month")).InnerText = $date.Month
        $root.AppendChild($xml.CreateElement("Year")).InnerText = $date.Year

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
        if (-not [string]::IsNullOrWhiteSpace($Gallery.parody)) {
            $descriptionLines += "Parody: $($Gallery.parody)"
        }
        if (-not [string]::IsNullOrWhiteSpace($Gallery.characters)) {
            $descriptionLines += "Characters: $($Gallery.characters)"
        }
        $descriptionLines += "Type: $($Gallery.type)"
        $descriptionLines += "Pages: $($Gallery.count)"
        $descriptionLines += "Language: $($Gallery.language)"
        $description = $descriptionLines -join "`n"

        $genreArray = @(
            ($Gallery.tags -split ', ' | Where-Object { $_ -ne '' })
            if (-not [string]::IsNullOrWhiteSpace($Gallery.group_name)) { $Gallery.group_name }
            if (-not [string]::IsNullOrWhiteSpace($Gallery.parody)) { $Gallery.parody }
            if (-not [string]::IsNullOrWhiteSpace($Gallery.characters)) { $Gallery.characters }
            if (-not [string]::IsNullOrWhiteSpace($Gallery.type)) { $Gallery.type }
            if (-not [string]::IsNullOrWhiteSpace($Gallery.language)) { $Gallery.language }
        ) | Where-Object { $_ -ne '' } # Filter out empty strings
        
        $detailsJsonContent = @{
            title = $Gallery.title
            artist = $Gallery.artist
            description = $description
            genre = $genreArray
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
    $archiveName = "Hitomi_Metadata_($($DirectoryLabel))_$($CurrentDate).7z"
	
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
    Write-Host "Preparing galleries for database insertion..." -ForegroundColor Blue
    $infoFiles = Get-ChildItem -Path $MetadataDirectory -Filter "*.json" -Recurse
    $insertQueries = @()

    foreach ($file in $infoFiles) {
        try {
            $jsonContent = Get-Content -LiteralPath $file.FullName | ConvertFrom-Json
            if ($null -eq $jsonContent) {
                Write-Host "Error: Could not read or parse JSON file: $($file.FullName)" -ForegroundColor Red
                continue
            }
            $checkQuery = "SELECT 1 FROM Galleries WHERE gallery_id = $($jsonContent.gallery_id)"
            $exists = Invoke-SqliteQuery -DataSource $DatabasePath -Query $checkQuery
            if ($exists) {
                Write-Host "(Skip) Gallery ID $($jsonContent.gallery_id) already exists in the database." -ForegroundColor Yellow
                continue
            }
            $fixed_Title = $jsonContent.title -replace "'", "''"
            $fixed_TitleJPN = $jsonContent.title_jpn -replace "'", "''"
           
            $fixed_tags = ($jsonContent.tags | ForEach-Object { $_ -replace "'", "''" }) -join ', '
            $fixed_artist = ($jsonContent.artist | ForEach-Object { $_ -replace "'", "''" }) -join ', '
            $fixed_group_name = ($jsonContent.group | ForEach-Object { $_ -replace "'", "''" }) -join ', '
            $fixed_parody = ($jsonContent.parody | ForEach-Object { $_ -replace "'", "''" }) -join ', '
            $fixed_characters = ($jsonContent.characters | ForEach-Object { $_ -replace "'", "''" }) -join ', '
            $FixedDirectoryLabel = $DirectoryLabel -replace "'", "''"
			
            $insertData = @{
                gallery_id = $jsonContent.gallery_id
                title = $fixed_Title
                title_jpn = $fixed_TitleJPN
                type = $jsonContent.type
                language = $jsonContent.language
                lang = $jsonContent.lang
                post_date = $jsonContent.date
                tags = $fixed_tags
                artist = $fixed_artist
                group_name = $fixed_group_name
                parody = $fixed_parody
                characters = $fixed_characters
                count = [int]$jsonContent.count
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
            $insertQueries += "INSERT INTO Galleries ($columns) VALUES ($values);"
            Write-Host "Found new gallery with ID $($jsonContent.gallery_id)..." -ForegroundColor Green
        }
        catch {
            Write-Host "Error: An error occurred while processing file '$($file.FullName)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
        }
    }

    if ($insertQueries.Count -gt 0) {
        Write-Host "Executing transaction to insert $($insertQueries.Count) galleries..." -ForegroundColor Blue
        $transactionQuery = "BEGIN TRANSACTION;`n" + ($insertQueries -join "`n") + "`nCOMMIT;"
        Invoke-SqliteQuery -DataSource $DatabasePath -Query $transactionQuery
        Write-Host "Successfully inserted $($insertQueries.Count) new galleries into the database." -ForegroundColor Green
    } else {
        Write-Host "No new galleries to insert into the database." -ForegroundColor Yellow
    }
}
##########################################################################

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
            # Use the global $DownloadPath from (config) Hitomi.ps1
##########################################################################
            $lastFetchDateQuery = "SELECT last_fetch_date FROM URL WHERE url = '$URL'"
            $lastFetchDate = (Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $lastFetchDateQuery).last_fetch_date

            if (-not $lastFetchDate) {
                $dateFilter = '2000, 1, 1, 0, 0, 0'
            } else {
                $date = [datetime]::ParseExact($lastFetchDate, "yyyy-MM-dd HH:mm:ss", $null)
                $dateFilter = "$($date.Year), $($date.Month), $($date.Day), $($date.Hour), $($date.Minute), $($date.Second)"

                # Check if enough time has passed since last fetch
                $timeSinceLastFetch = (New-TimeSpan -Start $date -End (Get-Date)).TotalSeconds
                if ($timeSinceLastFetch -lt $GalleryDLMetadataCooldownSeconds) {
                    Write-Host "`nSkipping $Label ($URL). Last fetch was $($timeSinceLastFetch) seconds ago, which is less than the $($GalleryDLMetadataCooldownSeconds) second cooldown." -ForegroundColor Yellow
                    continue # Skip to the next item in the UrlList
                }
            }
            Write-Host "`nFetching $Label ($($URL))..." -ForegroundColor Cyan
			
			#creates metadata folder
			$MetadataArchiveFolder = Join-Path $AbsoluteDownloadPath "MetadataTemp\$Label"
			if (-not (Test-Path -Path $MetadataArchiveFolder)) {
				New-Item -Path $MetadataArchiveFolder -ItemType Directory -Force | Out-Null
			}
##########################################################################
            $command = "$GalleryDLPath --config `"$AbsoluteConfigPath`" -d `"$AbsoluteDownloadPath`" -o directory='[""MetadataTemp"", ""$Label""]' --post-filter 'datetime($dateFilter) <= date or terminate()' "
            if ($CreateMetadataJson) {
                # $command += "--write-info-json "
                $command += "-P 'metadata@post' "
                $command += "-O filename='({gallery_id}) {title[:$MaxTitleCharacters]}.json' "
                $command += "-O exclude='[`"frames`"]' "
            }
            if ($GalleryDLVerbose) {
                $command += "--verbose "
            }
            $command += "--no-download --range 0 `"$URL`""
			
            Write-Host "Executing command: $command" -ForegroundColor Blue
            $currentDate = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
            # Invoke-Expression -Command $command *>&1
            Invoke-Expression -Command $command
##########################################################################
            $result = Handle-GalleryDlExitCode -ExitCode $LASTEXITCODE
            if ($result -eq 'success') {
                $updateQuery = "INSERT OR REPLACE INTO URL (url, last_fetch_date) VALUES ('$URL', '$currentDate');"
                Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $updateQuery
				
				$stopwatch_main.Stop()
				Write-Host "Finished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
##########################################################################
            } else {
				Write-Host "Gallery-DL error: $($result)." -ForegroundColor Red
			}
        }
		$stopwatch_main.Stop()
		Write-Host "`nFinished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
    }
    catch {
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
                    Write-Host "`nProcessing metadata in directory: $MetadataDir (Label: $DirectoryLabel)..." -ForegroundColor Blue
                    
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
			Write-Host "Available columns for query: gallery_id [int], title [string], title_jpn [string], type [string], language [string], lang [string], post_date [string], tags [string], artist [string], group_name [string], parody [string], characters [string], count [int], label [string], downloaded [int|0/1], favorite [int|0/1], deleted [int|0/1], duplicate_or_language_preference [int|0/1]" -ForegroundColor Green
			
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
					$galleryTitle = $gallery.title
					$galleryUrl = "https://hitomi.la/galleries/$($galleryId).html"
	
					Write-Host "`nProcessing gallery: $galleryTitle" -ForegroundColor Blue
	
					#region Path and Filename Resolution
					$psResolvedDirectory = $DirectoryVariable
					$groupOrArtistValue = if (-not [string]::IsNullOrWhiteSpace($gallery.group_name)) { $gallery.group_name } else { $gallery.artist }
					$psResolvedDirectory = $psResolvedDirectory -replace '%Group_else_Artist%', $groupOrArtistValue
##########################################################################
					foreach ($prop in $gallery.PSObject.Properties) {
						if ($prop.Name -eq 'post_date') {
							$match = [regex]::Match($psResolvedDirectory, '%post_date_([^%]+)%')
							if ($match.Success) {
								$dateFormat = $match.Groups[1].Value
								$formattedDate = (Get-Date $gallery.post_date).ToString($dateFormat)
								$psResolvedDirectory = $psResolvedDirectory -replace $match.Value, $formattedDate
							}
						} elseif ($prop.Name -eq 'title') {
							$placeholder = "%title%" # truncate title to max length 
							$truncatedTitle = if ($prop.Value.Length -gt $MaxTitleCharacters) { 
								$prop.Value.Substring(0, $MaxTitleCharacters) 
							} else { 
								$prop.Value 
							} 
							$psResolvedDirectory = $psResolvedDirectory -replace $placeholder, $truncatedTitle 	
						} else {
							$placeholder = "%$($prop.Name)%"
							$psResolvedDirectory = $psResolvedDirectory -replace $placeholder, $prop.Value
						}
					}
##########################################################################
					$unixTimestamp = [long]([datetime]::Parse($gallery.post_date).Subtract((Get-Date "1970-01-01")).TotalSeconds)
					$psResolvedDirectory = $psResolvedDirectory -replace '%unix_timestamp%', $unixTimestamp
	
					$invalidPathChars = [System.IO.Path]::GetInvalidPathChars()
					$invalidFileNameChars = [System.IO.Path]::GetInvalidFileNameChars()
					$allInvalidChars = ($invalidPathChars + $invalidFileNameChars | Where-Object { $_ -ne '/' -and $_ -ne '\' } | Select-Object -Unique) -join ''
					$regex = "[$([regex]::Escape($allInvalidChars))]"
					$sanitizedDirectoryName = $psResolvedDirectory -replace $regex, ''
					
					$galleryMainFolder = Join-Path -Path $AbsoluteDownloadPath -ChildPath $sanitizedDirectoryName
					$galleryChapterFolder = if ($TachiyomiCompatibility) { Join-Path -Path $galleryMainFolder -ChildPath "Chapter" } else { $galleryMainFolder }
##########################################################################
					$gdlFilenameFormat = $FilenameVariable
					$groupOrArtistValue = if (-not [string]::IsNullOrWhiteSpace($gallery.group_name)) { $gallery.group_name } else { $gallery.artist }
					$gdlFilenameFormat = $gdlFilenameFormat -replace '%Group_else_Artist%', $groupOrArtistValue
					foreach ($prop in $gallery.PSObject.Properties) {
						if ($prop.Name -eq 'post_date') {
							$match = [regex]::Match($gdlFilenameFormat, '%post_date_([^%]+)%')
							if ($match.Success) {
								$dateFormat = $match.Groups[1].Value
								$formattedDate = (Get-Date $gallery.post_date).ToString($dateFormat)
								$gdlFilenameFormat = $gdlFilenameFormat -replace $match.Value, $formattedDate
							}
						} elseif ($prop.Name -eq 'title') {
							$placeholder = "%title%" # truncate title to max length 
							$truncatedTitle = if ($prop.Value.Length -gt $MaxTitleCharacters) { 
								$prop.Value.Substring(0, $MaxTitleCharacters) 
							} else { 
								$prop.Value 
							} 
							$gdlFilenameFormat = $gdlFilenameFormat -replace $placeholder, $truncatedTitle 	
						} else {
							$placeholder = "%$($prop.Name)%"
							$gdlFilenameFormat = $gdlFilenameFormat -replace $placeholder, $prop.Value
						}
					}
					$unixTimestamp = [long]([datetime]::Parse($gallery.post_date).Subtract((Get-Date "1970-01-01")).TotalSeconds)
					$gdlFilenameFormat = $gdlFilenameFormat -replace '%unix_timestamp%', $unixTimestamp
	
					$gdlFilenameFormat = $gdlFilenameFormat -replace '%num%', '{num}'
					$gdlFilenameFormat = $gdlFilenameFormat -replace '%extension%', '{extension}'
##########################################################################
					$gdlMetadataFilenameFormat = $MetadataFilenameVariable
					$gdlMetadataFilenameFormat = $gdlMetadataFilenameFormat -replace '%Group_else_Artist%', $groupOrArtistValue
					foreach ($prop in $gallery.PSObject.Properties) {
						if ($prop.Name -eq 'post_date') {
							$match = [regex]::Match($gdlMetadataFilenameFormat, '%post_date_([^%]+)%')
							if ($match.Success) {
								$dateFormat = $match.Groups[1].Value
								$formattedDate = (Get-Date $gallery.post_date).ToString($dateFormat)
								$gdlMetadataFilenameFormat = $gdlMetadataFilenameFormat -replace $match.Value, $formattedDate
							}
						} elseif ($prop.Name -eq 'title') {
							$placeholder = "%title%" # truncate title to max length 
							$truncatedTitle = if ($prop.Value.Length -gt $MaxTitleCharacters) { 
								$prop.Value.Substring(0, $MaxTitleCharacters) 
							} else { 
								$prop.Value 
							} 
							$gdlMetadataFilenameFormat = $gdlMetadataFilenameFormat -replace $placeholder, $truncatedTitle 	
						} else {
							$placeholder = "%$($prop.Name)%"
							$gdlMetadataFilenameFormat = $gdlMetadataFilenameFormat -replace $placeholder, $prop.Value
						}
					}
					$gdlMetadataFilenameFormat = $gdlMetadataFilenameFormat -replace '%id%', $gallery.gallery_id
					$gdlMetadataFilenameFormat += ".json"
	
					#endregion
##########################################################################
					$gdlArgs = @(
						"--config", $AbsoluteConfigPath,
						# "-o", "cache.file=$AbsoluteCachePath",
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
					
					if ($UseArchiveForDownloads) {
						$gdlArgs += "--download-archive", "$AbsoluteDownloadArchivePath"
					}
					
					if ($GalleryDLVerbose) {
						$gdlArgs += "--verbose"
					}
					
					$gdlArgs += $galleryUrl
	
					Write-Host "Executing command: $GalleryDLPath $($gdlArgs -join ' ')" -ForegroundColor Cyan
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
								$coverPath = Join-Path -Path $GalleryMainFolder -ChildPath "cover$($firstImage.Extension)"
								Copy-Item -LiteralPath $firstImage.FullName -Destination $coverPath -Force
								$CoverName = "cover$($firstImage.Extension)"
								Write-Host "Created $CoverName." -ForegroundColor Green
							} else {
								Write-Host "Found no image in $GalleryChapterFolder to create a cover with" -ForegroundColor Yellow
							}
						}
##########################################################################
						$updateQuery = "UPDATE Galleries SET downloaded = 1 WHERE gallery_id = $galleryId"
						Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $updateQuery
						Write-Host "Successfully updated database for gallery: $galleryTitle" -ForegroundColor Green
					}
					elseif ($result -eq 'not_found') {
						Write-Host "Marking gallery as deleted due to 404 error: $galleryTitle" -ForegroundColor Yellow
						$updateQuery = "UPDATE Galleries SET deleted = 1 WHERE gallery_id = $galleryId"
						Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $updateQuery
					}
					else {
						Write-Host "Skipping $galleryTitle due to previous errors." -ForegroundColor Yellow
					}
				}
				catch {
					Write-Host "Error: An error occurred while processing gallery '$($gallery.title)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
				}
			}
##########################################################################
        } else {
			Write-Host "Found 0 results." -ForegroundColor Red
		}
##########################################################################
		$stopwatch_main.Stop()
		Write-Host "Finished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
    }
    catch {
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
                Write-Host "Scanning favorite directory: $favDir" -ForegroundColor Blue
                $infoFiles = Get-ChildItem -Path $favDir -Filter "*.json" -Recurse | Where-Object { $_.Name -ne "details.json" }

                foreach ($file in $infoFiles) {
                    try {
                        $jsonContent = Get-Content -Path $file.FullName | ConvertFrom-Json
                        $galleryId = $jsonContent.gallery_id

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
                            Write-Host "Warning: .json file in '$($file.DirectoryName)' does not contain a gallery_id. Skipping." -ForegroundColor Yellow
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

        Write-Host "Available columns for search: gallery_id [int], title [string], title_jpn [string], type [string], language [string], lang [string], post_date [string], tags [string], artist [string], group_name [string], parody [string], characters [string], count [int], label [string], downloaded [int|0/1], favorite [int|0/1], deleted [int|0/1], duplicate_or_language_preference [int|0/1]" -ForegroundColor Green
        
        if (!($WhereClause)) {
            $WhereClause = Read-Host "Enter WHERE clause to search the database (e.g., language = 'english' AND count > 50)"
        }

        if ([string]::IsNullOrWhiteSpace($whereClause)) {
            Write-Host "Empty WHERE clause. Aborting search." -ForegroundColor Yellow
            return
        }

        $query = "SELECT * FROM Galleries WHERE $whereClause"
        Write-Host "Executing query: $query" -ForegroundColor Blue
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
					# if (!$gallery.group -eq $null) {
						# Write-Host "Group: $($gallery.group)"
					# }
                    # Write-Host "Artist(s): $($gallery.artist)"
                    # Write-Host "Tags: $($gallery.tags)"
                    # Write-Host "Language: $($gallery.language)"
                    # Write-Host "Post Date: $($gallery.post_date)"
                    # Write-Host "Pages: $($gallery.count)"
                    # Write-Host "--------------------------------"
					
					Write-Color "Gallery ID: ", "$($gallery.gallery_id)" -Color Green, White
					Write-Color "Title: ", "$($gallery.title)" -Color Green, White
					if (![string]::IsNullOrEmpty($gallery.group)) {
						Write-Color "Group(s): ", "$($gallery.group)" -Color Green, White
					}
					Write-Color "Artist(s): ", "$($gallery.artist)" -Color Green, White
					if (![string]::IsNullOrEmpty($gallery.parody)) {
						Write-Color "Parody: ", "$($gallery.parody)" -Color Green, White
					}
					if (![string]::IsNullOrEmpty($gallery.characters)) {
						Write-Color "Character(s): ", "$($gallery.characters)" -Color Green, White
					}
					Write-Color "Tags: ", "$($gallery.tags)" -Color Green, White
					Write-Color "Language: ", "$($gallery.language)" -Color Green, White
					Write-Color "Post Date: ", "$($gallery.post_date)" -Color Green, White
					Write-Color "Type: ", "$($gallery.type)" -Color Green, White
					Write-Color "Pages: ", "$($gallery.count)" -Color Green, White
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
            
            $_ | Add-Member -MemberType NoteProperty -Name 'NormalizedTitle' -Value $normalizedTitle -Force
            $_ | Add-Member -MemberType NoteProperty -Name 'CompositeKey' -Value "$($normalizedTitle)::$($_.artist)" -Force
            $_
        }
##########################################################################
        $groupedGalleries = $galleriesWithNormalizedTitle | Group-Object -Property CompositeKey

        $galleriesToUpdate = [System.Collections.Generic.List[object]]::new()

        # 4. Iterate through groups and apply logic
        foreach ($group in $groupedGalleries) {
            if ($group.Count -le 1) { continue } # No duplicates in this group

            Write-Host "Processing group: $($group.Name)" -ForegroundColor Blue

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
                    [int]$_.count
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
			
            Write-Host "  Keeping: $($galleryToKeep.title) (ID: $($galleryToKeep.gallery_id)) (language: $($galleryToKeep.language)) (pages: $($galleryToKeep.count)) (date: $($galleryToKeep.post_date)) (Decensored: $decensored)" -ForegroundColor Green

            $duplicates = $sortedGroup | Where-Object { $_.gallery_id -ne $galleryToKeep.gallery_id }
            
            foreach($dup in $duplicates){
				#check if decensored
				$decensored = if ($dup.title -like '*decensored*') { $true } else { $false }
                Write-Host "  Marking as duplicate_or_language_preference: $($dup.title) (ID: $($dup.gallery_id)) (language: $($dup.language)) (pages: $($dup.count))  (date: $($dup.post_date)) (Decensored: $decensored)" -ForegroundColor Yellow
                $galleriesToUpdate.Add($dup.gallery_id)
            }
        }
##########################################################################
        # 5. Update database
        if ($galleriesToUpdate.Count -gt 0) {
            $idsToUpdate = $galleriesToUpdate -join ','
            $updateQuery = "UPDATE Galleries SET duplicate_or_language_preference = 1 WHERE gallery_id IN ($idsToUpdate)"
            
            Write-Host "`nSetting $($galleriesToUpdate.Count) galleries (out of $($galleries.Count)) as duplicate_or_language_preference in the database..." -ForegroundColor Blue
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
function Rename-HitomiItems
{
    <#
    .SYNOPSIS
        Renames gallery folders and files based on metadata from the database.
    #>
    try {
        $stopwatch_main = [System.Diagnostics.Stopwatch]::StartNew()

        if (-not $RenameDirectories) {
            Write-Host "Warning: No rename directories specified in config.ps1. Skipping rename operation." -ForegroundColor Yellow
            return
        }

        foreach ($renameDir in $RenameDirectories) {
            Write-Host "Scanning directory for renaming: $renameDir" -ForegroundColor Blue
            $infoFiles = Get-ChildItem -LiteralPath $renameDir -Filter "*.json" -Recurse | Where-Object { $_.Name -ne "details.json" }

            if ($infoFiles.Count -eq 0) {
                Write-Host "No metadata files found in $renameDir" -ForegroundColor Yellow
                continue
            }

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

            foreach ($item in $galleryData.Values) {
                $folder = $item.Folder
                $infoFile = $item.InfoFile
                try {
                    $jsonContent = Get-Content -LiteralPath $infoFile.FullName | ConvertFrom-Json
                    $galleryId = $jsonContent.gallery_id

                    if (-not $galleryId) {
                        Write-Host "Warning: .json file in '$($folder.FullName)' does not contain a gallery_id. Skipping." -ForegroundColor Yellow
                        continue
                    }

                    $query = "SELECT * FROM Galleries WHERE gallery_id = $galleryId"
                    $gallery = Invoke-SqliteQuery -DataSource $AbsoluteDatabasePath -Query $query

                    if (-not $gallery) {
                        Write-Host "Warning: Gallery with ID $galleryId not found in the database. Skipping." -ForegroundColor Yellow
                        continue
                    }
                    
                    Write-Host "`nProcessing gallery: $($gallery.title)" -ForegroundColor Blue

                    #region Path and Filename Resolution
                    $psResolvedDirectory = $DirectoryVariable
                    $groupOrArtistValue = if (-not [string]::IsNullOrWhiteSpace($gallery.group_name)) { $gallery.group_name } else { $gallery.artist }
                    $psResolvedDirectory = $psResolvedDirectory -replace '%Group_else_Artist%', $groupOrArtistValue
                    
                    foreach ($prop in $gallery.PSObject.Properties) {
                        if ($prop.Name -eq 'post_date') {
                            $match = [regex]::Match($psResolvedDirectory, '%post_date_([^%]+)%')
                            if ($match.Success) {
                                $dateFormat = $match.Groups[1].Value
                                $formattedDate = (Get-Date $gallery.post_date).ToString($dateFormat)
                                $psResolvedDirectory = $psResolvedDirectory -replace $match.Value, $formattedDate
                            }
                        } elseif ($prop.Name -eq 'title') {
							$placeholder = "%title%"
							$truncatedTitle = if ($prop.Value.Length -gt $MaxTitleCharacters) { 
								$prop.Value.Substring(0, $MaxTitleCharacters) 
							} else { 
								$prop.Value 
							} 
							$psResolvedDirectory = $psResolvedDirectory -replace $placeholder, $truncatedTitle 	
						} else {
							$placeholder = "%$($prop.Name)%"
							$psResolvedDirectory = $psResolvedDirectory -replace $placeholder, $prop.Value
						}
                    }
                    
                    $unixTimestamp = [long]([datetime]::Parse($gallery.post_date).Subtract((Get-Date "1970-01-01")).TotalSeconds)
                    $psResolvedDirectory = $psResolvedDirectory -replace '%unix_timestamp%', $unixTimestamp
    
                    $invalidPathChars = [System.IO.Path]::GetInvalidPathChars()
                    $invalidFileNameChars = [System.IO.Path]::GetInvalidFileNameChars()
                    $allInvalidChars = ($invalidPathChars + $invalidFileNameChars | Where-Object { $_ -ne '/' -and $_ -ne '\' } | Select-Object -Unique) -join ''
                    $regex = "[$([regex]::Escape($allInvalidChars))]"
                    $sanitizedDirectoryName = $psResolvedDirectory -replace $regex, ''
                    
                    $baseFilename = $FilenameVariable
                    $baseFilename = $baseFilename -replace '%Group_else_Artist%', $groupOrArtistValue
                    foreach ($prop in $gallery.PSObject.Properties) {
						if ($prop.Name -eq 'post_date') {
							$match = [regex]::Match($baseFilename, '%post_date_([^%]+)%')
							if ($match.Success) {
								$dateFormat = $match.Groups[1].Value
								$formattedDate = (Get-Date $gallery.post_date).ToString($dateFormat)
								$baseFilename = $baseFilename -replace $match.Value, $formattedDate
							}
						} elseif ($prop.Name -eq 'title') {
							$placeholder = "%title%"
							$truncatedTitle = if ($prop.Value.Length -gt $MaxTitleCharacters) { 
								$prop.Value.Substring(0, $MaxTitleCharacters) 
							} else { 
								$prop.Value 
							} 
							$baseFilename = $baseFilename -replace $placeholder, $truncatedTitle 	
						} elseif ($prop.Name -ne 'count' -and $prop.Name -ne 'num') {
							$placeholder = "%$($prop.Name)%"
							$baseFilename = $baseFilename -replace $placeholder, $prop.Value
						}
					}
                    $unixTimestamp = [long]([datetime]::Parse($gallery.post_date).Subtract((Get-Date "1970-01-01")).TotalSeconds)
					$baseFilename = $baseFilename -replace '%unix_timestamp%', $unixTimestamp
                    $baseFilename = $baseFilename -replace $regex, ''

                    $metadataFilename = $MetadataFilenameVariable
                    $metadataFilename = $metadataFilename -replace '%Group_else_Artist%', $groupOrArtistValue
                    foreach ($prop in $gallery.PSObject.Properties) {
                        if ($prop.Name -eq 'post_date') {
							$match = [regex]::Match($metadataFilename, '%post_date_([^%]+)%')
							if ($match.Success) {
								$dateFormat = $match.Groups[1].Value
								$formattedDate = (Get-Date $gallery.post_date).ToString($dateFormat)
								$metadataFilename = $metadataFilename -replace $match.Value, $formattedDate
							}
						} elseif ($prop.Name -eq 'title') {
							$placeholder = "%title%"
							$truncatedTitle = if ($prop.Value.Length -gt $MaxTitleCharacters) { 
								$prop.Value.Substring(0, $MaxTitleCharacters) 
							} else { 
								$prop.Value 
							} 
							$metadataFilename = $metadataFilename -replace $placeholder, $truncatedTitle 	
						} else {
							$placeholder = "%$($prop.Name)%"
							$metadataFilename = $metadataFilename -replace $placeholder, $prop.Value
						}
                    }
                    $metadataFilename = $metadataFilename -replace '%id%', $gallery.gallery_id
                    $metadataFilename = ($metadataFilename -replace $regex, '') + ".json"
                    #endregion
                    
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
                            $newFilename = $newFilename.Replace("%num%", $numOnly)
                            $newFilename = $newFilename.Replace("%count%", $gallery.count)
                            $newFilename = $newFilename.Replace("%extension%", $file.Extension.TrimStart('.'))
                            
                            $newFilePath = Join-Path -Path $contentFolder -ChildPath $newFilename
                            if($file.FullName -ne $newFilePath){
                                Rename-Item -LiteralPath $file.FullName -NewName $newFilename -ErrorAction Stop
                                Write-Host "Renamed file to $newFilename" -ForegroundColor Green
                            }
                        }
                    }

                    # Rename metadata file
                    $newMetadataPath = Join-Path -Path (Split-Path $infoFile.FullName -Parent) -ChildPath $metadataFilename
                    if($infoFile.FullName -ne $newMetadataPath) {
                        Rename-Item -LiteralPath $infoFile.FullName -NewName $metadataFilename -ErrorAction Stop
                        Write-Host "Renamed metadata file to $metadataFilename" -ForegroundColor Green
                    }

                    # Rename/Move main gallery folder
                    $newGalleryPath = Join-Path -Path $renameDir -ChildPath $sanitizedDirectoryName
                    if ($folder.FullName -ne $newGalleryPath) {
                        $oldParentFolder = $folder.Parent

                        $parentDir = Split-Path -Path $newGalleryPath -Parent
                        if (-not (Test-Path -LiteralPath $parentDir)) {
                            New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
                        }
                        Move-Item -LiteralPath $folder.FullName -Destination $newGalleryPath -Force
                        Write-Host "Moved/Renamed directory to $newGalleryPath" -ForegroundColor Green
                        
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
                    }

                } catch {
                    Write-Host "Error: An error occurred while processing folder '$($folder.FullName)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
                }
            }
        }

        $stopwatch_main.Stop()
        Write-Host "Finished in $($stopwatch_main.Elapsed.TotalSeconds) seconds." -ForegroundColor Green
    }
    catch {
        Write-Host "Error: An unexpected error occurred in Rename-HitomiItems (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
    }
}
#endregion
##########################################################################
#region Main Menu
function Show-Menu {
    # Clear-Host
    Write-Host "`n============== Gallery-DL Hitomi.la Manager ==============" -ForegroundColor Green
	# Write-Host "1. Fetch Gallery Metadata" -ForegroundColor Blue
	# Write-Host "2. Import Gallery Info to DB" -ForegroundColor Blue
	# Write-Host "3. Download Galleries by SQL Query" -ForegroundColor Blue
	# Write-Host "4. Search Database by SQL Query" -ForegroundColor Blue
	# Write-Host "5. Mark Favorites" -ForegroundColor Blue
	# Write-Host "Q. Quit" -ForegroundColor Blue
	Write-Color "1. ", "Fetch Gallery Metadata" -Color Green, Green
	Write-Color "2. ", "Import Gallery Info to DB" -Color Green, Green
	Write-Color "3. ", "Download Galleries by SQL Query" -Color Green, Green
	Write-Color "4. ", "Search Database by SQL Query" -Color Green, Green
	Write-Color "5. ", "Mark Favorites" -Color Green, Green
	Write-Color "6. ", "Mark Duplicates" -Color Green, Green
    Write-Color "7. ", "Rename Items" -Color Green, Green
	Write-Color "Q. ", "Quit" -Color Green, Green
    Write-Host "============================================================" -ForegroundColor Green
}
##########################################################################
Test-Modules
##########################################################################
if ($Function) {
	# Start logging
	$CurrentDate = Get-Date -Format "yyyyMMdd_HHmmss"
	Start-Transcript -Path "$PSScriptRoot/logs/Hitomi_$($CurrentDate).log" -Append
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
        'Rename-HitomiItems' { Rename-HitomiItems }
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
		Start-Transcript -Path "$PSScriptRoot/logs/Hitomi_$($CurrentDate).log" -Append
        switch ($choice) {
            '1' { Invoke-GalleryDL }
            '2' { Import-GalleryInfo }
            '3' {
                Download-Gallery
            }
            '4' { Search-Database }
            '5' { Mark-Favorites }
            '6' { Mark-DuplicateGalleries }
            '7' { Rename-HitomiItems }
            'q' { return }
        }
		Stop-Transcript
        [console]::beep()
        # Pause
    }
}
#endregion
##########################################################################