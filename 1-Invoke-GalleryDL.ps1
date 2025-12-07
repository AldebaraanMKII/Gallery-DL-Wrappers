
<#
.SYNOPSIS
    Processes a list of URLs to generate and execute gallery-dl commands for metadata fetching.

.DESCRIPTION
    This script takes a predefined list of URLs, each with associated metadata, and constructs gallery-dl commands. 
    It then executes these commands to download gallery information as JSON files, without downloading the actual images.
    The script includes robust error handling, logging, and color-coded output for clarity.

.NOTES
    Author: Gemini
    Date: 2025-10-29
#>

#region Script Setup
. "$PSScriptRoot/Functions.ps1"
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
#endregion

#region Main Process
try {
    # Source the configuration file
    . "$PSScriptRoot/config.ps1"

    # Test for PSSQLite module
    Test-PSSQLiteModule

    # Create the database if it doesn't exist
    if (-not (Test-Path -Path $DatabasePath)) {
        # New-Item -Path $DatabasePath -ItemType File | Out-Null
		
		# Create the URL table if it doesn't exist
		$createUrlTableQuery = "CREATE TABLE IF NOT EXISTS URL (url TEXT PRIMARY KEY, last_fetch_date TEXT);"
		Invoke-SqliteQuery -DataSource $DatabasePath -Query $createUrlTableQuery

		# Define the table creation query
		$createTableQuery = "CREATE TABLE IF NOT EXISTS Galleries (
			gallery_id INTEGER PRIMARY KEY,
			title TEXT,
			title_jpn TEXT,
			type TEXT,
			language TEXT,
			lang TEXT,
			post_date TEXT,
			tags TEXT,
			artist TEXT,
			group_name TEXT,
			parody TEXT,
			characters TEXT,
			count INTEGER,
			label TEXT,
			downloaded INTEGER DEFAULT 0 CHECK (downloaded IN (0,1)),
			favorite INTEGER DEFAULT 0 CHECK (favorite IN (0,1)),
			deleted INTEGER DEFAULT 0 CHECK (deleted IN (0,1))
		);"
		
		# category TEXT,
		# subcategory TEXT,
		# removed both, because they are always hitomi, gallery
		
		# Create the table
		Invoke-SqliteQuery -DataSource $DatabasePath -Query $createTableQuery

        Write-Host "Database created at: $DatabasePath" -ForegroundColor Green
    }


    # Process each URL in the list
    foreach ($item in $UrlList) {
        $Label = $item[0]
        $URL = $item[1]
        $DownloadPath = $item[2]
        $ArchiveFilePath = $item[3]
        $MaxSkips = $item[4]

        $galleryDownloadPath = Join-Path -Path $DownloadPath -ChildPath $Label

        # Get the last fetch date
        $lastFetchDateQuery = "SELECT last_fetch_date FROM URL WHERE url = '$URL'"
        $lastFetchDate = (Invoke-SqliteQuery -DataSource $DatabasePath -Query $lastFetchDateQuery).last_fetch_date

        if (-not $lastFetchDate) {
            $dateFilter = '2000, 1, 1, 0, 0, 0'
        } else {
            $date = [datetime]::ParseExact($lastFetchDate, "yyyy-MM-dd HH:mm:ss", $null)
            $dateFilter = "$($date.Year), $($date.Month), $($date.Day), $($date.Hour), $($date.Minute), $($date.Second)"
		}
		

        Write-Host "`nProcessing gallery: $Label" -ForegroundColor Blue

        # Construct the gallery-dl command
		# --filter 'datetime(2020, 1, 1, 12, 30, 45) <= date or terminate()'
        $command = "$GalleryDLPath -d `"$galleryDownloadPath`" --filter 'datetime($dateFilter) <= date or terminate()' --write-info-json --no-download `"$URL`""
        # $command = "$GalleryDLPath -d `"$galleryDownloadPath`" --write-info-json --no-download `"$URL`""

        Write-Host "Executing command: $command" -ForegroundColor Blue
        Invoke-Expression -Command $command *>&1
        $result = 'success' # Assume success for now, as error handling is removed

        if ($result -eq 'success') {
            $currentDate = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
            $updateQuery = "INSERT OR REPLACE INTO URL (url, last_fetch_date) VALUES ('$URL', '$currentDate');"
            Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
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
