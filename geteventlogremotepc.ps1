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
