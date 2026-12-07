<#
.SYNOPSIS
    Installs an EXE package on one or more remote computers.

.DESCRIPTION
    Copies the installer from the local computer to each target over PowerShell
    Remoting, runs it with the supplied vendor-specific arguments, and removes
    the temporary installer after execution.

.PARAMETER ExePath
    Local path to the EXE installer.

.PARAMETER ExeArgs
    Installer-specific command-line arguments, such as /quiet or /S.

.PARAMETER ComputerName
    One or more remote computer names.

.PARAMETER ComputerListFile
    UTF-8 text file containing one computer name per line. Blank lines and lines
    beginning with # are ignored.

.PARAMETER TimeoutSeconds
    Maximum installation time per computer in seconds. Defaults to 1800.

.PARAMETER LogPath
    Optional path to the RemoteMgmt JSONL operation log.

.PARAMETER ResultPath
    Optional path to export the per-computer results as CSV.

.EXAMPLE
    .\deployexeonpc.ps1 -ExePath C:\Packages\setup.exe -ExeArgs '/quiet /norestart' -ComputerName PC01,PC02

.EXAMPLE
    .\deployexeonpc.ps1 -ExePath C:\Packages\setup.exe -ExeArgs '/S' -ComputerListFile .\computers.txt

.NOTES
    Requires administrative privileges on each target and enabled PowerShell Remoting.
    EXE installer arguments and silent-install switches vary by vendor.
#>
#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$ExePath,

    [string]$ExeArgs = '',

    [string[]]$ComputerName,

    [string]$ComputerListFile,

    [ValidateRange(1, 86400)]
    [int]$TimeoutSeconds = 1800,

    [string]$LogPath,

    [string]$ResultPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'remotemgmt.psm1') -Force

if (-not [string]::IsNullOrWhiteSpace($LogPath)) {
    $env:REMOTEMGMT_LOG_PATH = $LogPath
}

$hasComputerNames = $null -ne $ComputerName -and $ComputerName.Count -gt 0
$hasComputerListFile = -not [string]::IsNullOrWhiteSpace($ComputerListFile)
if ($hasComputerNames -eq $hasComputerListFile) {
    throw 'Specify exactly one of -ComputerName or -ComputerListFile.'
}

$resolvedExePath = (Resolve-Path -LiteralPath $ExePath -ErrorAction Stop).Path
if (-not (Test-Path -LiteralPath $resolvedExePath -PathType Leaf) -or
    [System.IO.Path]::GetExtension($resolvedExePath) -ine '.exe') {
    throw "ExePath must point to an existing .exe file: $ExePath"
}

if ($hasComputerListFile) {
    $computerNames = @(
        Get-Content -LiteralPath $ComputerListFile -Encoding UTF8 -ErrorAction Stop |
            ForEach-Object { $_.Trim() } |
            Where-Object { $_ -and -not $_.StartsWith('#') }
    )
}
else {
    $computerNames = @($ComputerName | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}
$computerNames = @($computerNames | Select-Object -Unique)
if ($computerNames.Count -eq 0) {
    throw 'No computer names were provided.'
}

$results = @(
    foreach ($targetComputer in $computerNames) {
        if ($PSCmdlet.ShouldProcess($targetComputer, "Install $([System.IO.Path]::GetFileName($resolvedExePath))")) {
            Install-ExeOnRemotePC -ComputerName $targetComputer `
                -ExePath $resolvedExePath `
                -ExeArgs $ExeArgs `
                -TimeoutSeconds $TimeoutSeconds
        }
        else {
            [pscustomobject]@{
                ComputerName = $targetComputer
                ExePath      = $resolvedExePath
                Status       = 'Skipped'
                Success      = $false
                ExitCode     = $null
                NeedsReboot  = $false
                Message      = 'Installation was not started.'
            }
        }
    }
)

if (-not [string]::IsNullOrWhiteSpace($ResultPath)) {
    $results | Export-Csv -LiteralPath $ResultPath -NoTypeInformation -Encoding UTF8 -ErrorAction Stop
}

$results
