<# Deploy MSI packages on remote computers
.SYNOPSIS:
    Deploys an MSI package to remote computers using PowerShell remoting and Active Directory.
.DESCRIPTION:
    The MSI package is copied to the remote Windows\Temp directory over WinRM,
    installed, and removed. Targets are processed concurrently.
.PARAMETER ThrottleLimit
    Maximum number of computers processed at the same time. Defaults to 5.
.PARAMETER LogPath
    Optional path to the JSONL deployment log.
.NOTES:
    - The script requires administrative privileges on the remote computer.
    - Requires PowerShell remoting to be enabled on the remote computer.
    - Requires installed Active Directory module for PowerShell.
    - Compatibility: Windows PowerShell 5.1, PowerShell 7+.
#>

[CmdletBinding()]
param (
    [string]$LogPath,

    [ValidateRange(1, 64)]
    [int]$ThrottleLimit = 5
)

Import-Module ActiveDirectory
Import-Module remotemgmt
. (Join-Path $PSScriptRoot 'RemoteMgmt.ScriptHelpers.ps1')

$script:MsiOperationId = [Guid]::NewGuid().ToString()
$script:MsiSuccessCount = 0
$script:MsiFailureCount = 0

if (-not [string]::IsNullOrWhiteSpace($LogPath)) {
    $env:REMOTEMGMT_LOG_PATH = $LogPath
}

function Write-MsiResultLog {
    param (
        [string]$ComputerName,
        [ValidateSet('Started', 'Succeeded', 'Failed')]
        [string]$Status,
        [string]$Message,
        [string]$MsiPath
    )

    Write-RemoteMgmtScriptLog `
        -OperationId $script:MsiOperationId `
        -FunctionName 'Deploy-MsiToRemoteComputer' `
        -ComputerName $ComputerName `
        -Status $Status `
        -Message $Message `
        -Parameters ([ordered]@{ MsiPath = $MsiPath })
}

function Deploy-MsiToRemoteComputer {
    param (
        [Parameter(Mandatory)]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [string]$MsiPath
    )

    $session = $null
    $remoteMsiPath = $null
    $operationError = $null
    $cleanupError = $null
    $remoteMsiName = '{0}-{1}.msi' -f `
        [System.IO.Path]::GetFileNameWithoutExtension($MsiPath), [Guid]::NewGuid().ToString('N')

    try {
        $session = New-PSSession -ComputerName $ComputerName -ErrorAction Stop
        $remoteMsiPath = Invoke-Command -Session $session -ArgumentList $remoteMsiName -ScriptBlock {
            param ($MsiName)

            $tempDirectory = Join-Path $env:SystemRoot 'Temp'
            if (-not (Test-Path -LiteralPath $tempDirectory -PathType Container)) {
                New-Item -Path $tempDirectory -ItemType Directory -Force -ErrorAction Stop | Out-Null
            }
            Join-Path $tempDirectory $MsiName
        } -ErrorAction Stop

        Copy-Item -LiteralPath $MsiPath -Destination $remoteMsiPath -ToSession $session -Force -ErrorAction Stop
        Invoke-Command -Session $session -ArgumentList $remoteMsiPath -ScriptBlock {
            param ($PathToMsi)

            if (-not (Test-Path -LiteralPath $PathToMsi -PathType Leaf)) {
                throw "MSI-пакет не найден на компьютере: $PathToMsi"
            }

            $arguments = @('/i', "`"$PathToMsi`"", '/quiet /norestart')
            $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $arguments -PassThru -ErrorAction Stop
            if (-not $process.WaitForExit(1800 * 1000)) {
                try { $process.Kill() }
                catch { Write-Verbose "Не удалось остановить msiexec.exe: $($_.Exception.Message)" }
                throw 'Установка MSI превысила таймаут 1800 секунд.'
            }

            if ($process.ExitCode -notin @(0, 3010, 1641)) {
                throw "msiexec.exe завершился с кодом $($process.ExitCode)."
            }
        } -ErrorAction Stop
    }
    catch {
        $operationError = $_.Exception.Message
    }
    finally {
        if ($null -ne $session) {
            if (-not [string]::IsNullOrWhiteSpace($remoteMsiPath)) {
                try {
                    Invoke-Command -Session $session -ArgumentList $remoteMsiPath -ScriptBlock {
                        param ($PathToMsi)
                        if (Test-Path -LiteralPath $PathToMsi -PathType Leaf) {
                            Remove-Item -LiteralPath $PathToMsi -Force -ErrorAction Stop
                        }
                    } -ErrorAction Stop
                }
                catch {
                    $cleanupError = $_.Exception.Message
                }
            }

            Remove-PSSession -Session $session -ErrorAction SilentlyContinue
        }
    }

    $errors = @($operationError, $cleanupError) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    [pscustomobject]@{
        ComputerName = $ComputerName
        Success      = ($errors.Count -eq 0)
        Message      = if ($errors.Count -eq 0) {
            "MSI-пакет успешно развёрнут на $ComputerName."
        }
        elseif ($null -ne $operationError -and $null -ne $cleanupError) {
            "$operationError Ошибка очистки: $cleanupError"
        }
        elseif ($null -ne $operationError) {
            $operationError
        }
        else {
            "MSI установлен, но не удалось удалить файл $remoteMsiPath. Ошибка: $cleanupError"
        }
    }
}

Write-Host "Журнал результатов: $(Get-RemoteMgmtLogPath)" -ForegroundColor Yellow
Write-Host 'Starting MSI deployment on remote computers...'
Write-Host 'This script will deploy an MSI package to remote computers using PowerShell remoting and Active Directory.'
Write-Host 'Please ensure that you have administrative privileges on the remote computers and that PowerShell remoting is enabled.'
Write-Host 'Choose method to deploy the MSI package:'
Write-Host '1. Deploy to specific computers'
Write-Host '2. Deploy to computers in a specific AD group'
Write-Host '3. Deploy to all computers in AD'
Write-Host '4. Read from a text file containing computer names (one per line)'
$choicePCdep = Read-Host 'Enter your choice (1, 2, 3, or 4)'
Write-Host "You selected option $choicePCdep"
Write-Host 'Please provide the path to the MSI package you want to deploy (e.g., C:\path\to\your\package.msi):'
$msiPath = Read-Host 'Enter the full path to the MSI package'
if (-not (Test-Path -LiteralPath $msiPath -PathType Leaf)) {
    $message = "The specified MSI package path does not exist: $msiPath"
    Write-Host "$message Please check the path and try again."
    Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
    exit
}

$computerNames = @()
switch ($choicePCdep) {
    1 {
        Write-Host 'You selected to deploy to specific computers.'
        Write-Host 'Please provide the names of the target computers (comma-separated, e.g., Computer1,Computer2,Computer3):'
        $computerNamesInput = Read-Host 'Enter the computer names'
        $computerNames = @($computerNamesInput -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
    }
    2 {
        Write-Host 'You selected to deploy to computers in a specific AD group.'
        Write-Host 'Please provide the name of the AD group containing the target computers:'
        $adGroupName = Read-Host 'Enter the AD group name'
        try {
            $computerNames = @(
                Get-ADGroupMember -Identity $adGroupName -Recursive |
                    Where-Object { $_.objectClass -eq 'computer' } |
                    Select-Object -ExpandProperty Name
            )
        }
        catch {
            $message = "Failed to retrieve computers from the specified AD group '$adGroupName'. Error: $($_.Exception.Message)"
            Write-Host $message
            Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
            exit
        }

        if ($computerNames.Count -eq 0) {
            $message = "No computers found in the specified AD group '$adGroupName'."
            Write-Host "$message Please check the group name and try again."
            Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
            exit
        }
        Write-Host "Found $($computerNames.Count) computers in the AD group '$adGroupName'."
    }
    3 {
        Write-Host 'You selected to deploy to all computers in AD.'
        try {
            $computerNames = @(Get-ADComputer -Filter * | Select-Object -ExpandProperty Name)
        }
        catch {
            $message = "Failed to retrieve computers from Active Directory. Error: $($_.Exception.Message)"
            Write-Host $message
            Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
            exit
        }

        if ($computerNames.Count -eq 0) {
            $message = 'No computers found in Active Directory.'
            Write-Host "$message Please check your AD configuration and try again."
            Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
            exit
        }
        Write-Host "Found $($computerNames.Count) computers in Active Directory."
    }
    4 {
        Write-Host 'You selected to read computer names from a text file.'
        $filePath = Read-Host 'Enter the path to the text file containing computer names'
        if (-not (Test-Path $filePath)) {
            $message = "File not found: $filePath"
            Write-Host $message
            Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
            exit
        }
        $computerNames = @(Get-Content -LiteralPath $filePath |
            ForEach-Object { $_.Trim() } |
            Where-Object { $_ -ne '' })
    }
    Default {
        $message = "Invalid deployment method selected: $choicePCdep"
        Write-Host $message
        Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
        $script:MsiFailureCount++
    }
}

if ($choicePCdep -in @('1', '2', '3', '4') -and $computerNames.Count -gt 0) {
    Write-Host "Компьютеров к обработке: $($computerNames.Count); одновременно: $ThrottleLimit" -ForegroundColor Yellow
    $runspaceInitialState = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    $functionDefinition = (Get-Item 'Function:\Deploy-MsiToRemoteComputer').Definition
    $runspaceInitialState.Commands.Add(
        [System.Management.Automation.Runspaces.SessionStateFunctionEntry]::new(
            'Deploy-MsiToRemoteComputer',
            $functionDefinition
        )
    )

    $runspacePool = [runspacefactory]::CreateRunspacePool(1, $ThrottleLimit, $runspaceInitialState, $Host)
    $runspacePool.Open()
    $pending = New-Object System.Collections.Generic.List[object]
    $completedRows = New-Object object[] $computerNames.Count
    $completedCount = 0

    try {
        for ($index = 0; $index -lt $computerNames.Count; $index++) {
            $computerName = $computerNames[$index]
            Write-MsiResultLog -ComputerName $computerName -Status Started `
                -Message 'Начато развёртывание MSI-пакета.' -MsiPath $msiPath

            $powershell = [powershell]::Create()
            $powershell.RunspacePool = $runspacePool
            try {
                $asyncResult = $powershell.AddCommand('Deploy-MsiToRemoteComputer').
                    AddParameter('ComputerName', $computerName).
                    AddParameter('MsiPath', $msiPath).
                    BeginInvoke()
                $pending.Add([pscustomobject]@{
                    Index       = $index
                    ComputerName = $computerName
                    PowerShell  = $powershell
                    AsyncResult = $asyncResult
                })
            }
            catch {
                $powershell.Dispose()
                $row = [pscustomobject]@{
                    ComputerName = $computerName
                    Success      = $false
                    Message      = "Не удалось запустить параллельную обработку: $($_.Exception.Message)"
                }
                $completedRows[$index] = $row
                $script:MsiFailureCount++
                $completedCount++
                $message = "Не удалось развернуть MSI-пакет на $computerName. Ошибка: $($row.Message)"
                Write-Host $message -ForegroundColor Red
                Write-MsiResultLog -ComputerName $computerName -Status Failed `
                    -Message $message -MsiPath $msiPath
                Write-Progress -Activity 'Развёртывание MSI-пакета' -Status $computerName `
                    -PercentComplete ([int](100 * $completedCount / $computerNames.Count))
            }
        }

        while ($pending.Count -gt 0) {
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
                        Success      = $false
                        Message      = "Ошибка параллельной обработки: $($_.Exception.Message)"
                    }
                }
                finally {
                    $task.PowerShell.Dispose()
                }

                $completedRows[$task.Index] = $row
                $pending.RemoveAt($pendingIndex)
                $completedCount++

                if ($row.Success) {
                    $script:MsiSuccessCount++
                    Write-Host $row.Message -ForegroundColor Green
                    Write-MsiResultLog -ComputerName $row.ComputerName -Status Succeeded `
                        -Message $row.Message -MsiPath $msiPath
                }
                else {
                    $script:MsiFailureCount++
                    $message = "Не удалось развернуть MSI-пакет на $($row.ComputerName). Ошибка: $($row.Message)"
                    Write-Host $message -ForegroundColor Red
                    Write-MsiResultLog -ComputerName $row.ComputerName -Status Failed `
                        -Message $message -MsiPath $msiPath
                }

                Write-Progress -Activity 'Развёртывание MSI-пакета' -Status $row.ComputerName `
                    -PercentComplete ([int](100 * $completedCount / $computerNames.Count))
                $madeProgress = $true
            }

            if (-not $madeProgress) {
                Start-Sleep -Milliseconds 200
            }
        }
    }
    finally {
        foreach ($task in $pending) {
            $task.PowerShell.Stop()
            $task.PowerShell.Dispose()
        }
        $runspacePool.Close()
        $runspacePool.Dispose()
    }

    Write-Progress -Activity 'Развёртывание MSI-пакета' -Completed
}

$summary = "Итого: успешно $($script:MsiSuccessCount), ошибок $($script:MsiFailureCount)."
Write-Host $summary -ForegroundColor Yellow
Write-MsiResultLog -ComputerName '' -Status $(if ($script:MsiFailureCount -gt 0) { 'Failed' } else { 'Succeeded' }) `
    -Message $summary -MsiPath $msiPath
