<#
.SYNOPSIS
    Contains shared functions used by other scripts in this project.

.DESCRIPTION
    This script provides a centralized location for functions that are used by multiple scripts.
    This promotes code reuse and simplifies maintenance.

.NOTES
    Author: Gemini
    Date: 2025-10-29
#>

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


