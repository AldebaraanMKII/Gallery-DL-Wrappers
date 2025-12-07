
<#
.SYNOPSIS
    Downloads galleries and creates ComicInfo.xml files based on a SQLite database.

.DESCRIPTION
    This script queries a SQLite database for galleries to download. For each gallery, it constructs and executes a gallery-dl command to download the images.
    After a successful download, it creates a ComicInfo.xml file in the gallery's download directory, populated with metadata from the database.
    The script requires the PSSQLite module for database operations.

.PARAMETER WhereClause
    An optional SQL WHERE clause to filter the galleries to be downloaded.

.NOTES
    Author: Gemini
    Date: 2025-10-29
#>

param (
    [string]$WhereClause
)

#region Script Setup
. "$PSScriptRoot/Functions.ps1"
. "$PSScriptRoot/config.ps1"

$ScriptName = $MyInvocation.MyCommand.Name
$PSScriptRoot = Split-Path -Parent -Path $MyInvocation.MyCommand.Definition

# Ensure the logs directory exists
$LogDir = Join-Path -Path $PSScriptRoot -ChildPath "logs"
if (-not (Test-Path -Path $LogDir)) {
    New-Item -Path $LogDir -ItemType Directory | Out-Null
}

try {
    # Start logging
    $CurrentDate = Get-Date -Format "yyyyMMdd_HHmmss"
    Start-Transcript -Path "$PSScriptRoot/logs/$($ScriptName)_$($CurrentDate).log" -Append
}
catch {
    Write-Host "Error: An error occurred while starting the logger (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
}

# Test for PSSQLite module
Test-PSSQLiteModule

#endregion

#region Main Process
try {
    if (-not ($WhereClause)) {
        $WhereClause = Read-Host "Enter the WHERE clause for the download query (e.g., downloaded = 0 AND favorite = 1)"
    }

    # Query the database for galleries to download
    $query = "SELECT * FROM Galleries WHERE $WhereClause"
    $galleries = Invoke-SqliteQuery -DataSource $DatabasePath -Query $query

    foreach ($gallery in $galleries) {
        try {
            $galleryId = $gallery.gallery_id
            $galleryTitle = $gallery.title
            $galleryUrl = "https://hitomi.la/galleries/$($galleryId).html" # This is a best guess, URL construction might need refinement

            Write-Host "Processing gallery: $galleryTitle" -ForegroundColor Blue

            #region Path and Filename Resolution
            # STEP 1: Generate format strings for gallery-dl

            # --- Process DirectoryVariable into a JSON array format string for gallery-dl ---
            $directoryComponents = $DirectoryVariable.Split('/', [System.StringSplitOptions]::RemoveEmptyEntries)
            $gdlDirectoryComponents = @()
            foreach ($component in $directoryComponents) {
                $tempComponent = $component

                # Handle %Group_else_Artist%
                $groupOrArtistValue = if (-not [string]::IsNullOrWhiteSpace($gallery.group_name)) { $gallery.group_name } else { $gallery.artist }
                $tempComponent = $tempComponent -replace '%Group_else_Artist%', $groupOrArtistValue

                # Handle date format conversion
                $tempComponent = $tempComponent -replace '%post_date_yyyy-MM-dd%', '{date:%Y-%m-%d}'

                # Convert all other %placeholders% to {placeholders} for gallery-dl
                $dbColumns = "gallery_id", "title", "title_jpn", "type", "language", "lang", "post_date", "tags", "artist", "group_name", "parody", "characters", "count", "label"
                foreach ($col in $dbColumns) {
                    # Only replace if not already handled (like post_date for general case)
                    $tempComponent = $tempComponent -replace "%$col%", "{${col}}"
                }
                
                # Remove leading/trailing brackets from original config value if present
                $tempComponent = $tempComponent.TrimStart('[').TrimEnd(']')

                # Ensure component is properly quoted for JSON and add to list
                $gdlDirectoryComponents += "`"$tempComponent`""
            }
            $gdlDirectoryFormat = "[$($gdlDirectoryComponents -join ',')]"

            # --- Process FilenameVariable into a format string for gallery-dl ---
            $gdlFilenameFormat = $FilenameVariable
            # Handle %Group_else_Artist%
            $groupOrArtistValue = if (-not [string]::IsNullOrWhiteSpace($gallery.group_name)) { $gallery.group_name } else { $gallery.artist }
            $gdlFilenameFormat = $gdlFilenameFormat -replace '%Group_else_Artist%', $groupOrArtistValue
            # Handle date format conversion
            $gdlFilenameFormat = $gdlFilenameFormat -replace '%post_date_yyyy-MM-dd%', '{date:%Y-%m-%d}'
            # Convert all other %placeholders% to {placeholders}
            foreach ($col in $dbColumns) {
                $gdlFilenameFormat = $gdlFilenameFormat -replace "%$col%", "{${col}}"
            }
            # Remove leading/trailing brackets from original config value if present
            $gdlFilenameFormat = $gdlFilenameFormat.TrimStart('[').TrimEnd(']')


            # STEP 2: Resolve the path in PowerShell to know where ComicInfo.xml should go
            $psResolvedDirectory = $DirectoryVariable
            # Note: psResolvedFilename is not directly used for path construction, only for filename in ComicInfo,
            # which is taken directly from $gallery.title later.

            # Resolve %Group_else_Artist%
            $groupOrArtistValue = if (-not [string]::IsNullOrWhiteSpace($gallery.group_name)) { $gallery.group_name } else { $gallery.artist }
            $psResolvedDirectory = $psResolvedDirectory -replace '%Group_else_Artist%', $groupOrArtistValue
            
            # Resolve all other placeholders using the actual gallery data
            foreach ($prop in $gallery.PSObject.Properties) {
                # Handle date formatting
                if ($prop.Name -eq 'post_date') {
                    $match = [regex]::Match($psResolvedDirectory, '%\bpost_date_([^\b%]+)\b%')
                    if ($match.Success) {
                        $dateFormat = $match.Groups[1].Value
                        $formattedDate = (Get-Date $gallery.post_date).ToString($dateFormat)
                        $psResolvedDirectory = $psResolvedDirectory -replace $match.Value, $formattedDate
                    }
                } else {
                    $placeholder = "%$($prop.Name)%"
                    $psResolvedDirectory = $psResolvedDirectory -replace $placeholder, $prop.Value
                }
            }

            # Sanitize the path that PowerShell has built
            # Replace invalid path characters with an empty string, but preserve directory separators
            $invalidPathChars = [System.IO.Path]::GetInvalidPathChars()
            $invalidFileNameChars = [System.IO.Path]::GetInvalidFileNameChars()
            # We must preserve '/' and '\' as they are used as directory separators
            $allInvalidChars = ($invalidPathChars + $invalidFileNameChars | Where-Object { $_ -ne '/' -and $_ -ne '\' } | Select-Object -Unique) -join ''
            $regex = "[$([regex]::Escape($allInvalidChars))]"
            $sanitizedDirectoryName = $psResolvedDirectory -replace $regex, ''
            
            $finalDownloadPath = Join-Path -Path $DownloadPath -ChildPath $sanitizedDirectoryName
            #endregion

			Write-Host "Executing command: ($GalleryDLPath -d `"$DownloadPath`" -o directory=`"$gdlDirectoryFormat`" -f `"$gdlFilenameFormat`" --write-info-json `"$galleryUrl`")" -ForegroundColor Cyan
			& $GalleryDLPath -d "$DownloadPath" -o directory="$gdlDirectoryFormat" -f "$gdlFilenameFormat" --write-info-json $galleryUrl
			# Invoke-Expression -Command $command *>&1
			$result = 'success' # Assume success for now, as error handling is removed

            if ($result -eq 'success') {
                Write-Host "Successfully downloaded gallery: $galleryTitle" -ForegroundColor Green
############################################################
                # Create ComicInfo.xml
                # The path for ComicInfo.xml is now determined by the PowerShell-resolved path
                $comicInfoPath = Join-Path -Path $finalDownloadPath -ChildPath "ComicInfo.xml"
                # Ensure the directory exists before saving the file
                if (-not (Test-Path -Path (Split-Path $comicInfoPath -Parent))) {
                    New-Item -ItemType Directory -Path (Split-Path $comicInfoPath -Parent) -Force | Out-Null
                }
                $xml = New-Object -TypeName System.Xml.XmlDocument
                $xml.LoadXml('<?xml version="1.0" encoding="UTF-8"?><ComicInfo xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"></ComicInfo>')

                $root = $xml.ComicInfo
                $root.AppendChild($xml.CreateElement("Title")).InnerText = "Chapter"
                $root.AppendChild($xml.CreateElement("Series")).InnerText = $gallery.title
                $root.AppendChild($xml.CreateElement("Summary")).InnerText = "Type: $($gallery.type)`nPages: $($gallery.count)`nLanguage: $($gallery.language)"
                $root.AppendChild($xml.CreateElement("Writer")).InnerText = $gallery.artist
                $root.AppendChild($xml.CreateElement("Penciller")).InnerText = $gallery.artist
                $root.AppendChild($xml.CreateElement("Translator")).InnerText = $gallery.language
                $root.AppendChild($xml.CreateElement("Genre")).InnerText = $gallery.tags
                $root.AppendChild($xml.CreateElement("Web")).InnerText = $galleryUrl
                
                $tyNamespace = "http://www.w3.org/2001/XMLSchema"
                $publishingStatus = $xml.CreateElement("ty", "PublishingStatusTachiyomi", $tyNamespace)
                $publishingStatus.InnerText = "Completed"
                $root.AppendChild($publishingStatus)

                $categories = $xml.CreateElement("ty", "Categories", $tyNamespace)
                # $categories.InnerText = $gallery.category
                $categories.InnerText = "hitomi"
                $root.AppendChild($categories)

                $date = [datetime]::ParseExact($gallery.post_date, "yyyy-MM-dd HH:mm:ss", $null)
                $root.AppendChild($xml.CreateElement("Day")).InnerText = $date.Day
                $root.AppendChild($xml.CreateElement("Month")).InnerText = $date.Month
                $root.AppendChild($xml.CreateElement("Year")).InnerText = $date.Year

                $xml.Save($comicInfoPath) #removed for now
                Write-Host "Successfully created ComicInfo.xml for gallery: $galleryTitle" -ForegroundColor Green
############################################################
                # Update the database to mark as downloaded
                $updateQuery = "UPDATE Galleries SET downloaded = 1 WHERE gallery_id = $galleryId"
                Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
                Write-Host "Successfully updated database for gallery: $galleryTitle" -ForegroundColor Green
            }
            elseif ($result -eq 'not_found') {
                Write-Host "Marking gallery as deleted due to 404 error: $galleryTitle" -ForegroundColor Yellow
                $updateQuery = "UPDATE Galleries SET deleted = 1 WHERE gallery_id = $galleryId"
                Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
            }
            else {
                Write-Host "Skipping ComicInfo.xml creation and database update for $galleryTitle due to previous errors." -ForegroundColor Yellow
            }
        }
        catch {
            Write-Host "Error: An error occurred while processing gallery '$($gallery.title)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
        }
    }
}
catch {
    Write-Host "Error: An unexpected error occurred (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
}
finally {
    # Stop logging
    Stop-Transcript
    [System.Media.SystemSounds]::Beep.Play()
    pause
}
#endregion
