#######################################################################
function Test-Modules {
    <#
    .SYNOPSIS
        Checks if the PSSQLite and PSWriteColor modules are installed and prompts the user to install it if it is not.
    #>
    try {
        if (-not (Get-Module -ListAvailable -Name PSSQLite)) {
            Write-Host "Warning: The PSSQLite module is not installed. This module is required for SQLite database operations." -ForegroundColor Yellow
            $install = Read-Host "Do you want to install it now? (y/n)"
            if ($install -eq 'y') {
                Write-Host "Installing PSSQLite module..." -ForegroundColor Blue
                Install-Module -Name "PSSQLite" -Force
                Write-Host "PSSQLite module installed successfully." -ForegroundColor Green
            }
            else {
                Write-Host "Error: PSSQLite module not installed. Aborting script." -ForegroundColor Red
                throw "PSSQLite module not installed."
            }
        }
        Import-Module PSSQLite
#######################################################################
        if (-not (Get-Module -ListAvailable -Name PSWriteColor)) {
            Write-Host "Warning: The PSWriteColor module is not installed. This module is required for SQLite database operations." -ForegroundColor Yellow
            $install = Read-Host "Do you want to install it now? (y/n)"
            if ($install -eq 'y') {
                Write-Host "Installing PSWriteColor module..." -ForegroundColor Blue
                Install-Module -Name "PSWriteColor" -Force
                Write-Host "PSWriteColor module installed successfully." -ForegroundColor Green
            }
            else {
                Write-Host "Error: PSWriteColor module not installed. Aborting script." -ForegroundColor Red
                throw "PSWriteColor module not installed."
            }
        }
        Import-Module PSWriteColor
    }
    catch {
        throw "An error occurred during PSSQLite/PSWriteColor module check or installation: $($_.Exception.Message)"
    }
}
#######################################################################
function Handle-GalleryDlExitCode {
    param (
        [int]$ExitCode
    )
    if ($ExitCode -eq 0) {
        return 'success'
    }

    Write-Host "gallery-dl process exited with code: $ExitCode" -ForegroundColor Red
    $errorMessage = switch ($ExitCode) {
        1   { "unspecified error" }
        2   { "cmdline arguments error" }
        4   { "http error" }
        8   { "challenge error (Cloudflare or DDoS-Guard)" }
        16  { "auth / login error" }
        32  { "user input error" }
        128 { "os error" }
        default { "unknown error" }
    }
    Write-Host "Error Type: $errorMessage" -ForegroundColor Red

    if ($ExitCode -eq 4) { # HTTP error, often 404
        return 'not_found'
    } else {
        return 'error'
    }
}
#######################################################################