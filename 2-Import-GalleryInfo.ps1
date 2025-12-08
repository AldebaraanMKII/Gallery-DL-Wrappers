<#
.SYNOPSIS
    Imports gallery metadata from info.json files into a SQLite database.

.DESCRIPTION
    This script scans specified directories for info.json files, created by gallery-dl.
    It then extracts the metadata from these files and imports it into a SQLite database.
    The script handles database and table creation, data insertion, and prevents duplicate entries.
    It requires the PSSQLite module for SQLite database operations.

.NOTES
    Author: Gemini
    Date: 2025-10-29
#>

#region Script Setup
. "$PSScriptRoot/Functions.ps1"
. "$PSScriptRoot/config.ps1"

$ScriptName = $MyInvocation.MyCommand.Name

# Ensure the logs directory exists
# $LogDir = Join-Path -Path $PSScriptRoot -ChildPath "logs"
# if (-not (Test-Path -Path $LogDir)) {
    # New-Item -Path $LogDir -ItemType Directory | Out-Null
# }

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
######################################################
#region Functions

function Move-And-Rename-Json-Files {
    param (
        [string]$SourceDirectory,
        [string]$DestinationDirectory
    )

    Write-Host "Moving and renaming json files..." -ForegroundColor Blue
    
    if (-not (Test-Path -Path $DestinationDirectory)) {
        New-Item -Path $DestinationDirectory -ItemType Directory -Force | Out-Null
    }
    # Find all info.json files in $SourceDirectory
    $infoFiles = Get-ChildItem -Path $SourceDirectory -Filter "*.json" -Recurse
    
    if ($infoFiles) {
        # Move files to temp dir
        foreach ($file in $infoFiles) {
            if(Test-Path -LiteralPath $file.FullName) {
                try {
                    $newName = "$($file.Directory.Name).json"
                    
                    # limit filename to 100 characters
                    $extension = [System.IO.Path]::GetExtension($newName)
                    $basename  = [System.IO.Path]::GetFileNameWithoutExtension($newName)
                    
                    # Truncate the basename to X characters
                    if ($basename.Length -gt 150) {
                        $basename = $basename.Substring(0,150)
                    }
                    
                    # Recombine basename + extension
                    $newName = $basename + $extension

                    $destination = Join-Path $DestinationDirectory $newName
                    # Write-Host "Moving $($file.FullName) to $destination..." -ForegroundColor Blue
                    Move-Item -LiteralPath $file.FullName -Destination $destination -Force
                } catch {
                    Write-Host "Error moving file $($file.FullName): $_" -ForegroundColor Red
                }
            }
        }
    }
    #remove initial metadata directory
    Remove-Item -Path $SourceDirectory -Recurse -Force
}

function Archive-Metadata-Files {
    param (
        [string]$MetadataDirectory,
        [string]$DirectoryLabel,
        [string]$CurrentDate
    )

    # Create archive
    $archiveName = "Hitomi_Metadata_($($DirectoryLabel))_$($CurrentDate).7z"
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
            # Write-Host "Processing file: $($file.FullName)" -ForegroundColor Blue
            $jsonContent = Get-Content -LiteralPath $file.FullName | ConvertFrom-Json
            
            if ($null -eq $jsonContent) {
                Write-Host "Error: Could not read or parse JSON file: $($file.FullName)" -ForegroundColor Red
                continue
            }

            # Check if the gallery already exists in the database
            $checkQuery = "SELECT 1 FROM Galleries WHERE gallery_id = $($jsonContent.gallery_id)"
            $exists = Invoke-SqliteQuery -DataSource $DatabasePath -Query $checkQuery

            if ($exists) {
                Write-Host "Gallery with ID $($jsonContent.gallery_id) already exists in the database. Skipping." -ForegroundColor Yellow
                continue
            }

            #fix apostrophe sql errors
            $fixed_Title       	  = $jsonContent.title 	     -replace "'", "''"
            $fixed_TitleJPN    	  = $jsonContent.title_jpn   -replace "'", "''"
            $fixed_tags        	  = $jsonContent.tags        -replace "'", "''"
            $fixed_artist      	  = $jsonContent.artist      -replace "'", "''"
            $fixed_group_name  	  = $jsonContent.group       -replace "'", "''"
            $fixed_parody      	  = $jsonContent.parody      -replace "'", "''"
            $fixed_characters  	  = $jsonContent.characters  -replace "'", "''"
            $FixedDirectoryLabel  = $DirectoryLabel          -replace "'", "''"


            # Prepare data for insertion
            $insertData = @{
                gallery_id = $jsonContent.gallery_id
                title = $fixed_Title
                title_jpn = $fixed_TitleJPN
                type = $jsonContent.type
                language = $jsonContent.language
                lang = $jsonContent.lang
                post_date = $jsonContent.date
                tags = $fixed_tags -join ', '
                artist = $fixed_artist -join ', '
                group_name = $fixed_group_name -join ', '
                parody = $fixed_parody -join ', '
                characters = $fixed_characters -join ', '
                count = [int]$jsonContent.count
                label = $FixedDirectoryLabel
            }
            
            # category = $jsonContent.category
            # subcategory = $jsonContent.subcategory

            # Construct the insert query
            $columns = $insertData.Keys -join ', '
            $values = ($insertData.GetEnumerator() | ForEach-Object {
                if ($_.Value -is [int] -or $_.Value -is [double] -or $_.Value -is [decimal]) {
                    $_.Value
                } else {
                    "'$($_.Value)'"
                }
            }) -join ', '
            $insertQuery = "INSERT INTO Galleries ($columns) VALUES ($values)"
            # Write-Host "Query: $insertQuery"
            
            # Insert the data
            Invoke-SqliteQuery -DataSource $DatabasePath -Query $insertQuery
            Write-Host "Successfully inserted gallery with ID $($jsonContent.gallery_id) into the database." -ForegroundColor Green
        }
        catch {
            Write-Host "Error: An error occurred while processing file '$($file.FullName)' (line $($_.InvocationInfo.ScriptLineNumber)): $($_.Exception.Message)" -ForegroundColor Red
        }
    }
}

#endregion
######################################################
#region Main Process
try {
######################################################
	# Go through each directory
	foreach ($Directory in $DirectoryPaths) {
		if (Test-Path -Path $Directory[0]) {
			Write-Host "`nProcessing $($Directory[0])..." -ForegroundColor Blue
			
			#get the label
			$DirectoryLabel = $Directory[1]
######################################################
			Move-And-Rename-Json-Files -SourceDirectory $Directory[0] -DestinationDirectory $MetadataDir
######################################################
			# Find all info.json in temp metadata directory
			$infoFiles = Get-ChildItem -Path $MetadataDir -Filter "*.json" -Recurse
		
			if ($infoFiles) {
				Archive-Metadata-Files -MetadataDirectory $MetadataDir -DirectoryLabel $DirectoryLabel -CurrentDate $CurrentDate
######################################################
				Add-Metadata-To-Database -MetadataDirectory $MetadataDir -DatabasePath $DatabasePath -DirectoryLabel $DirectoryLabel
######################################################
				# Post-process metadata files
				#
				if(Test-Path $MetadataDir) {
					Remove-Item -Path $MetadataDir -Recurse -Force
				}
				# Write-Host "`nStarting post-processing of metadata files for $($Directory[1])..." -ForegroundColor Blue
######################################################
######################################################
			} else {
				Write-Host "No .json files were found to process for $($Directory[0])." -ForegroundColor Yellow
			}
######################################################
		} else {
			Write-Host "Directory $($Directory[0]) doesn't exist. Skipping..." -ForegroundColor Yellow
		}
######################################################
	}
######################################################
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