<#
.SYNOPSIS
    Installs an EXE package on one or more remote computers.

.DESCRIPTION
    Copies the installer from the local computer to each target over PowerShell
    Remoting, runs it with the supplied vendor-specific arguments, and removes
    the temporary installer after execution. Targets are processed concurrently,
    up to the configured ThrottleLimit.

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

.PARAMETER ThrottleLimit
    Maximum number of computers processed at the same time. Defaults to 5.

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

    [ValidateRange(1, 64)]
    [int]$ThrottleLimit = 5,

    [string]$LogPath,

    [string]$ResultPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'remotemgmt.psm1') -Force
. (Join-Path $PSScriptRoot 'RemoteMgmt.ScriptHelpers.ps1')

if (-not [string]::IsNullOrWhiteSpace($LogPath)) {
    $env:REMOTEMGMT_LOG_PATH = $LogPath
}

$script:ExeDeploymentOperationId = [Guid]::NewGuid().ToString()

function Write-ExeDeploymentLog {
    param (
        [string]$ComputerName,
        [ValidateSet('Started', 'Succeeded', 'Failed', 'Skipped')]
        [string]$Status,
        [string]$Message,
        [System.Collections.IDictionary]$Parameters = @{}
    )

    Write-RemoteMgmtScriptLog `
        -OperationId $script:ExeDeploymentOperationId `
        -FunctionName 'Deploy-ExeToRemoteComputers' `
        -ComputerName $ComputerName `
        -Status $Status `
        -Message $Message `
        -Parameters $Parameters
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

$deploymentParameters = [ordered]@{
    ExePath        = $resolvedExePath
    TimeoutSeconds = $TimeoutSeconds
    ThrottleLimit  = $ThrottleLimit
    ComputerCount  = $computerNames.Count
}
Write-ExeDeploymentLog -ComputerName '' -Status Started `
    -Message 'Начато развёртывание EXE-пакета.' -Parameters $deploymentParameters

$results = New-Object object[] $computerNames.Count
$pending = New-Object System.Collections.Generic.List[object]
$modulePath = Join-Path $PSScriptRoot 'remotemgmt.psm1'
$workerScript = @'
param (
    [string]$ComputerName,
    [string]$ExePath,
    [string]$ExeArgs,
    [int]$TimeoutSeconds,
    [string]$ModulePath
)

Import-Module -Name $ModulePath -Force -ErrorAction Stop
Install-ExeOnRemotePC -ComputerName $ComputerName `
    -ExePath $ExePath `
    -ExeArgs $ExeArgs `
    -TimeoutSeconds $TimeoutSeconds
'@
$runspacePool = [runspacefactory]::CreateRunspacePool(1, $ThrottleLimit)
$nextIndex = 0
$completedCount = 0

try {
    $runspacePool.Open()

    while ($nextIndex -lt $computerNames.Count -or $pending.Count -gt 0) {
        while ($nextIndex -lt $computerNames.Count -and $pending.Count -lt $ThrottleLimit) {
            $index = $nextIndex
            $targetComputer = $computerNames[$index]
            $nextIndex++

            if (-not $PSCmdlet.ShouldProcess(
                    $targetComputer,
                    "Install $([System.IO.Path]::GetFileName($resolvedExePath))"
                )) {
                $results[$index] = [pscustomobject]@{
                    ComputerName = $targetComputer
                    ExePath      = $resolvedExePath
                    Status       = 'Skipped'
                    Success      = $false
                    ExitCode     = $null
                    NeedsReboot  = $false
                    Message      = 'Installation was not started.'
                }
                Write-ExeDeploymentLog -ComputerName $targetComputer -Status Skipped `
                    -Message 'Установка пропущена согласно ShouldProcess.' `
                    -Parameters ([ordered]@{
                        ExePath        = $resolvedExePath
                        TimeoutSeconds = $TimeoutSeconds
                        ThrottleLimit  = $ThrottleLimit
                    })
                $completedCount++
                continue
            }

            Write-ExeDeploymentLog -ComputerName $targetComputer -Status Started `
                -Message 'Начата установка EXE-пакета.' `
                -Parameters ([ordered]@{
                    ExePath        = $resolvedExePath
                    TimeoutSeconds = $TimeoutSeconds
                    ThrottleLimit  = $ThrottleLimit
                })

            $powershell = [powershell]::Create()
            $powershell.RunspacePool = $runspacePool
            try {
                $asyncResult = $powershell.AddScript($workerScript).
                    AddArgument($targetComputer).
                    AddArgument($resolvedExePath).
                    AddArgument($ExeArgs).
                    AddArgument($TimeoutSeconds).
                    AddArgument($modulePath).
                    BeginInvoke()
                $pending.Add([pscustomobject]@{
                    Index        = $index
                    ComputerName = $targetComputer
                    PowerShell   = $powershell
                    AsyncResult  = $asyncResult
                })
            }
            catch {
                $powershell.Dispose()
                $message = "Не удалось запустить параллельную обработку: $($_.Exception.Message)"
                $results[$index] = [pscustomobject]@{
                    ComputerName = $targetComputer
                    ExePath      = $resolvedExePath
                    Status       = 'Failed'
                    Success      = $false
                    ExitCode     = $null
                    NeedsReboot  = $false
                    Message      = $message
                }
                Write-ExeDeploymentLog -ComputerName $targetComputer -Status Failed `
                    -Message $message `
                    -Parameters ([ordered]@{
                        ExePath        = $resolvedExePath
                        TimeoutSeconds = $TimeoutSeconds
                        ThrottleLimit  = $ThrottleLimit
                    })
                $completedCount++
            }
        }

        $madeProgress = $false
        for ($pendingIndex = $pending.Count - 1; $pendingIndex -ge 0; $pendingIndex--) {
            $task = $pending[$pendingIndex]
            if (-not $task.AsyncResult.IsCompleted) {
                continue
            }

            try {
                $taskResult = @($task.PowerShell.EndInvoke($task.AsyncResult))
                if ($taskResult.Count -ne 1) {
                    throw "Worker вернул неожиданный результат (объектов: $($taskResult.Count))."
                }
                $row = $taskResult[0]
            }
            catch {
                $row = [pscustomobject]@{
                    ComputerName = $task.ComputerName
                    ExePath      = $resolvedExePath
                    Status       = 'Failed'
                    Success      = $false
                    ExitCode     = $null
                    NeedsReboot  = $false
                    Message      = "Ошибка параллельной обработки: $($_.Exception.Message)"
                }
            }
            finally {
                $task.PowerShell.Dispose()
            }

            $results[$task.Index] = $row
            $pending.RemoveAt($pendingIndex)
            $completedCount++

            $resultStatus = if ($row.Success) { 'Succeeded' } else { 'Failed' }
            Write-ExeDeploymentLog -ComputerName $row.ComputerName -Status $resultStatus `
                -Message $row.Message `
                -Parameters ([ordered]@{
                    ExePath        = $resolvedExePath
                    TimeoutSeconds = $TimeoutSeconds
                    ThrottleLimit  = $ThrottleLimit
                    ExitCode       = $row.ExitCode
                    NeedsReboot    = $row.NeedsReboot
                })
            Write-Progress -Activity 'Развёртывание EXE-пакета' -Status $row.ComputerName `
                -PercentComplete ([int](100 * $completedCount / $computerNames.Count))
            $madeProgress = $true
        }

        if (-not $madeProgress -and $pending.Count -gt 0) {
            Start-Sleep -Milliseconds 200
        }
    }
}
finally {
    foreach ($task in $pending) {
        $task.PowerShell.Stop()
        $task.PowerShell.Dispose()
    }
    if ($runspacePool.RunspacePoolStateInfo.State -eq 'Opened') {
        $runspacePool.Close()
    }
    $runspacePool.Dispose()
    Write-Progress -Activity 'Развёртывание EXE-пакета' -Completed
}

$results = @($results)

$successCount = @($results | Where-Object { $_.Success }).Count
$failureCount = @($results | Where-Object { $_.Status -eq 'Failed' }).Count
$skippedCount = @($results | Where-Object { $_.Status -eq 'Skipped' }).Count
$summary = "Развёртывание EXE-пакета завершено: успешно $successCount, ошибок $failureCount, пропущено $skippedCount."
$summaryStatus = if ($failureCount -gt 0) { 'Failed' } else { 'Succeeded' }
Write-ExeDeploymentLog -ComputerName '' -Status $summaryStatus `
    -Message $summary -Parameters $deploymentParameters

if (-not [string]::IsNullOrWhiteSpace($ResultPath)) {
    $results | Export-Csv -LiteralPath $ResultPath -NoTypeInformation -Encoding UTF8 -ErrorAction Stop
}

$results
