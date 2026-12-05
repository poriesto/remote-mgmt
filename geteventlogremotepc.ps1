<#
.SYNOPSIS
    Retrieves logs from multiple computers based on a specified log name and date range.

.DESCRIPTION
    The script reads a list of computer names from a file, retrieves logs from each computer based on the specified log name and date range, and saves the logs to a specified directory. The script can be
.PARAMETER  ComputerListFile
    Specifies the path to the file containing a list of computer names.
.PARAMETER Logname
    Specifies the name of the log to retrieve. The default value is "Application".
.PARAMETER DateShift
    Specifies the number of hours to shift the start time. The default value is 0.
.PARAMETER ThrottleLimit
    Specifies the maximum number of concurrent jobs to run. The default value is 5.
.PARAMETER LogPath
    Specifies the path where the logs will be saved. The default value is the current script directory.

.EXAMPLE
    .\Get-Logs.ps1 -ComputerListFile "C:\Computers.txt" -Logname "System" -DateShift 24 -ThrottleLimit 10 -LogPath "C:\Logs"

.NOTES
    Author: Aleksandr Savgirya
    Date: 2026-12-04
    Version: 1.0
#>
#Requires -Version 7.0

[CmdletBinding()]
param (
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$ComputerListFile,

    [ValidateNotNullOrEmpty()]
    [string]$Logname = "Application",

    [ValidateRange(0, 87600)]
    [int]$DateShift = 0,

    [ValidateRange(1, 64)]
    [int]$ThrottleLimit = 5,

    [ValidateNotNullOrEmpty()]
    [string]$LogPath = $PSScriptRoot
)

$computerList = @(
    Get-Content -LiteralPath $ComputerListFile -ErrorAction Stop -Encoding UTF8 |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ } |
        Select-Object -Unique
)

if ($computerList.Count -eq 0) {
    throw "The computer list file '$ComputerListFile' does not contain any computer names."
}

if (-not (Test-Path -LiteralPath $LogPath -PathType Container)) {
    New-Item -ItemType Directory -Path $LogPath -Force -ErrorAction Stop | Out-Null
}

$runTime = Get-Date
$currentDate = $runTime.ToString('yyyyMMdd')
$endTime = $runTime.AddHours(-$DateShift)
$startTime = $endTime.AddHours(-24)

$computerList | ForEach-Object -Parallel -ThrottleLimit $ThrottleLimit {
    $computerName = $_
    try {
        $logs = @(
            Get-WinEvent -ComputerName $computerName -FilterHashtable @{
                LogName   = $using:Logname
                StartTime = $using:startTime
                EndTime   = $using:endTime
            } -ErrorAction Stop |
                Select-Object Message, Id, TimeCreated
        )

        if ($logs.Count -eq 0) {
            Write-Warning "No logs retrieved from $computerName"
            return
        }

        $safeComputerName = $computerName -replace '[<>:"/\\|?*]', '_'
        $safeLogname = $using:Logname -replace '[<>:"/\\|?*]', '_'
        $outputName = "$safeComputerName-$safeLogname-$using:currentDate-$using:DateShift.csv"
        $outputPath = Join-Path -Path $using:LogPath -ChildPath $outputName
        $logs | Export-Csv -LiteralPath $outputPath -NoTypeInformation -Encoding UTF8 -ErrorAction Stop
        Write-Host "Logs saved to $outputPath"
    }
    catch {
        Write-Error "Failed to retrieve or save logs from $computerName`: $_"
    }
}
