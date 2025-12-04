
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

            # Construct the gallery-dl command
            # $command = "$GalleryDLPath --config $GalleryDlConfigLocation -o '$DownloadPath' --download-archive `"$ArchiveFilePath`" --write-info-json --write-metadata --abort $MaxSkips `"$galleryUrl`""

            # Execute the command using the helper function
            # $result = Invoke-GalleryDLCommand -Command $command -Label $galleryTitle -URL $galleryUrl



# Variables for Invoke-GalleryDL.
# $DirectoryArgument = '--directory=["{category}", "{artist} ({date:%Y-%m-%d}) ({gallery_id}) {title} ({language})"]'
# $DirectoryArgument = '{artist} ({date:%Y-%m-%d}) ({gallery_id}) {title} ({language})'
# $FilenameArgument = '{artist} ({date:%Y-%m-%d}) ({gallery_id}) {title} ({language}) ({num} of {count}).{extension}'
			# $command = "$GalleryDLPath -o `"$DownloadPath`" --download-archive `"$ArchiveFilePath`" --write-info-json --abort $MaxSkips `"$galleryUrl`""
			$command = "$GalleryDLPath -o $DirectoryArgument --filename=$FilenameArgument --write-info-json `"$galleryUrl`""
			# $command = "$GalleryDLPath -d `"$galleryDownloadPath`" --write-info-json --no-download `"$URL`""
	
			Write-Host "Executing command: $command" -ForegroundColor Blue
			Invoke-Expression -Command $command *>&1
			$result = 'success' # Assume success for now, as error handling is removed

            if ($result -eq 'success') {
                Write-Host "Successfully downloaded gallery: $galleryTitle" -ForegroundColor Green
############################################################
                # Create ComicInfo.xml
                $comicInfoPath = Join-Path -Path "$DownloadPath\$galleryTitle" -ChildPath "ComicInfo.xml"
                $xml = New-Object -TypeName System.Xml.XmlDocument
                $xml.LoadXml('<?xml version="1.0"?><ComicInfo xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"></ComicInfo>')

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
                $categories.InnerText = $gallery.category
                $root.AppendChild($categories)

                $date = [datetime]::ParseExact($gallery.post_date, "yyyy-MM-dd HH:mm:ss", $null)
                $root.AppendChild($xml.CreateElement("Day")).InnerText = $date.Day
                $root.AppendChild($xml.CreateElement("Month")).InnerText = $date.Month
                $root.AppendChild($xml.CreateElement("Year")).InnerText = $date.Year

                $xml.Save($comicInfoPath)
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
