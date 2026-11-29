<# Deploy msi on remote computers
.SYNOPSIS:
    Deploys an MSI package to remote computers using PowerShell remoting and Active Directory.
.DESCRIPTION:
    This script is designed to deploy an MSI package to remote computers.
.NOTES:
    - The script requires administrative privileges on the remote computer.
    - Requires PowerShell remoting to be enabled on the remote computer.
    - Requires installed Active Directory module for PowerShell.
    - Compatibility: Windows PowerShell 5.1, PowerShell 7+.
#>

[CmdletBinding()]
param (
    [string]$LogPath
)

Import-Module ActiveDirectory
Import-Module remotemgmt

$script:MsiOperationId = [Guid]::NewGuid().ToString()
$script:MsiLogLock = New-Object object
$script:MsiSuccessCount = 0
$script:MsiFailureCount = 0

if (-not [string]::IsNullOrWhiteSpace($LogPath)) {
    $env:REMOTEMGMT_LOG_PATH = $LogPath
}

function Get-MsiLogPath {
    $logPath = $env:REMOTEMGMT_LOG_PATH
    if ([string]::IsNullOrWhiteSpace($logPath)) {
        $logRoot = $env:ProgramData
        if ([string]::IsNullOrWhiteSpace($logRoot)) {
            $logRoot = [Environment]::GetFolderPath('LocalApplicationData')
        }
        if ([string]::IsNullOrWhiteSpace($logRoot)) {
            $logRoot = $HOME
        }
        $logPath = Join-Path (Join-Path $logRoot 'RemoteMgmt') 'remote-mgmt.jsonl'
    }
    return [System.IO.Path]::GetFullPath($logPath)
}

function Write-MsiResultLog {
    param (
        [string]$ComputerName,
        [ValidateSet('Started', 'Succeeded', 'Failed')]
        [string]$Status,
        [string]$Message,
        [string]$MsiPath
    )

    try {
        $logPath = Get-MsiLogPath
        $logDirectory = [System.IO.Path]::GetDirectoryName($logPath)
        if (-not [string]::IsNullOrWhiteSpace($logDirectory)) {
            [System.IO.Directory]::CreateDirectory($logDirectory) | Out-Null
        }

        $entry = [ordered]@{
            TimestampUtc = [DateTime]::UtcNow.ToString('o')
            OperationId  = $script:MsiOperationId
            Function     = 'Deploy-MsiToRemoteComputer'
            ComputerName = $ComputerName
            Target       = $ComputerName
            Parameters   = @{
                MsiPath = $MsiPath
            }
            Status       = $Status
            Message      = $Message
        }
        $line = ($entry | ConvertTo-Json -Compress) + [Environment]::NewLine

        [System.Threading.Monitor]::Enter($script:MsiLogLock)
        try {
            [System.IO.File]::AppendAllText(
                $logPath,
                $line,
                ([System.Text.UTF8Encoding]::new($false))
            )
        }
        finally {
            [System.Threading.Monitor]::Exit($script:MsiLogLock)
        }
    }
    catch {
        Write-Warning "Не удалось записать журнал развёртывания MSI: $_"
    }
}

function Deploy-MsiToRemoteComputer {
    param (
        [string]$ComputerName,
        [string]$MsiPath
    )

    Write-Host "Deploying MSI package to $ComputerName..."
    Write-MsiResultLog -ComputerName $ComputerName -Status Started -Message 'Начато развёртывание MSI-пакета.' -MsiPath $MsiPath

    try {
        $MsiName = Split-Path -Leaf $MsiPath
        $RemoteMsiPath = "C:\Temp\$MsiName"
        $DestinationPath = "\\$ComputerName\C$\Temp\$MsiName"
        Copy-Item -Path $MsiPath -Destination $DestinationPath -Force -ErrorAction Stop
        $installResult = Install-MsiOnRemotePC -ComputerName $ComputerName -MsiPath $RemoteMsiPath -MsiArgs '/quiet'
        if ($installResult -eq $false) {
            throw "Установка MSI на компьютере $ComputerName не была выполнена."
        }

        $message = "MSI-пакет успешно развёрнут на $ComputerName."
        Write-Host $message -ForegroundColor Green
        Write-MsiResultLog -ComputerName $ComputerName -Status Succeeded -Message $message -MsiPath $MsiPath
        $script:MsiSuccessCount++
        return $true
    }
    catch {
        $message = "Не удалось развернуть MSI-пакет на $ComputerName. Ошибка: $($_.Exception.Message)"
        Write-Host $message -ForegroundColor Red
        Write-MsiResultLog -ComputerName $ComputerName -Status Failed -Message $message -MsiPath $MsiPath
        $script:MsiFailureCount++
        return $false
    }
}

Write-Host "Журнал результатов: $(Get-MsiLogPath)" -ForegroundColor Yellow
Write-Host "Starting MSI deployment on remote computers..."
Write-Host "This script will deploy an MSI package to remote computers using PowerShell remoting and Active Directory."
Write-Host "Please ensure that you have administrative privileges on the remote computers and that PowerShell remoting is enabled."
Write-Host "Choose method to deploy the MSI package:"
Write-Host "1. Deploy to specific computers"
Write-Host "2. Deploy to computers in a specific AD group"
Write-Host "3. Deploy to all computers in AD"
$choicePCdep = Read-Host "Enter your choice (1, 2, or 3)"
Write-Host "You selected option $choicePCdep"
Write-Host "Please provide the path to the MSI package you want to deploy (e.g., C:\path\to\your\package.msi):"
$msiPath = Read-Host "Enter the full path to the MSI package"
if (-not (Test-Path $msiPath)) {
    $message = "The specified MSI package path does not exist: $msiPath"
    Write-Host "$message Please check the path and try again."
    Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
    exit
}   
switch ($choicePCdep) {
    1 {
        Write-Host "You selected to deploy to specific computers."
        Write-Host "Please provide the names of the target computers (comma-separated, e.g., Computer1,Computer2,Computer3):"
        $computerNamesInput = Read-Host "Enter the computer names"
        $computerNames = $computerNamesInput -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' }
        $computerNames | ForEach-Object { Deploy-MsiToRemoteComputer -ComputerName $_ -MsiPath $msiPath }
    }
    2 {
        Write-Host "You selected to deploy to computers in a specific AD group."
        Write-Host "Please provide the name of the AD group containing the target computers:"
        $adGroupName = Read-Host "Enter the AD group name"
        try {
            $computerNames = Get-ADGroupMember -Identity $adGroupName -Recursive | Where-Object { $_.objectClass -eq 'computer' } | Select-Object -ExpandProperty Name
            if ($computerNames.Count -eq 0) {
                $message = "No computers found in the specified AD group '$adGroupName'."
                Write-Host "$message Please check the group name and try again."
                Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
                Exit
            }
            else {
                Write-Host "Found $($computerNames.Count) computers in the AD group '$adGroupName'."
                $computerNames | ForEach-Object { Deploy-MsiToRemoteComputer -ComputerName $_ -MsiPath $msiPath }
            }
        }
        catch {
            $message = "Failed to retrieve computers from the specified AD group '$adGroupName'. Error: $($_.Exception.Message)"
            Write-Host $message
            Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
            Exit
        }
    }
    3 {
        Write-Host "You selected to deploy to all computers in AD."
        try {
            $computerNames = Get-ADComputer -Filter * | Select-Object -ExpandProperty Name
            if ($computerNames.Count -eq 0) {
                $message = "No computers found in Active Directory."
                Write-Host "$message Please check your AD configuration and try again."
                Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
                Exit
            }
            else {
                Write-Host "Found $($computerNames.Count) computers in Active Directory."
                $computerNames | ForEach-Object { Deploy-MsiToRemoteComputer -ComputerName $_ -MsiPath $msiPath }
            }
        }
        catch {
            $message = "Failed to retrieve computers from Active Directory. Error: $($_.Exception.Message)"
            Write-Host $message
            Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
            Exit
        }
    }
    Default {
        $message = "Invalid deployment method selected: $choicePCdep"
        Write-Host $message
        Write-MsiResultLog -ComputerName '' -Status Failed -Message $message -MsiPath $msiPath
        $script:MsiFailureCount++
    }
}

$summary = "Итого: успешно $($script:MsiSuccessCount), ошибок $($script:MsiFailureCount)."
Write-Host $summary -ForegroundColor Yellow
Write-MsiResultLog -ComputerName '' -Status $(if ($script:MsiFailureCount -gt 0) { 'Failed' } else { 'Succeeded' }) -Message $summary -MsiPath $msiPath