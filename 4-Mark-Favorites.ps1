<#
.SYNOPSIS
    Scans specified directories for galleries and marks them as favorites in the SQLite database.

.DESCRIPTION
    This script identifies galleries within predefined "favorite" directories and updates their status
    in the SQLite database, setting the 'favorite' flag to 1. It relies on the presence of an 'info.json'
    file within a gallery's directory to identify it.

.NOTES
    Author: Gemini
    Date: 2025-10-31
#>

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
    # Get favorite directories from config.ps1
    # $FavoriteDirectories is expected to be a list of paths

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
                    $galleryId = $jsonContent.gallery_id

                    if ($galleryId) {
                        # Check if the gallery exists in the database
                        $checkQuery = "SELECT 1 FROM Galleries WHERE gallery_id = $galleryId"
                        $exists = Invoke-SqliteQuery -DataSource $DatabasePath -Query $checkQuery

                        if ($exists) {
                            # Mark as favorite
                            $updateQuery = "UPDATE Galleries SET favorite = 1 WHERE gallery_id = $galleryId"
                            Invoke-SqliteQuery -DataSource $DatabasePath -Query $updateQuery
                            Write-Host "Gallery with ID $galleryId marked as favorite." -ForegroundColor Green
                        }
                        else {
                            Write-Host "Warning: Gallery with ID $galleryId found in favorite directory but not in database. Skipping." -ForegroundColor Yellow
                        }
                    }
                    else {
                        Write-Host "Warning: info.json file in '$($file.DirectoryName)' does not contain a gallery_id. Skipping." -ForegroundColor Yellow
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
    Write-Host "Error: An unexpected error occurred (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
}
finally {
    # Stop logging
    Stop-Transcript
    [System.Media.SystemSounds]::Beep.Play()
    pause
}
#endregion
