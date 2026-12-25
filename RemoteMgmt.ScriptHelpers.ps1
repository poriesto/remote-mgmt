$script:RemoteMgmtScriptLogLock = New-Object object

function Get-RemoteMgmtLogPath {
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

function Get-RemoteMgmtScriptLogAccount {
    if ([Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) {
        return [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    }

    return [Environment]::UserName
}

function Write-RemoteMgmtScriptLog {
    param (
        [Parameter(Mandatory)]
        [string]$OperationId,

        [Parameter(Mandatory)]
        [string]$FunctionName,

        [string]$ComputerName,

        [ValidateSet('Started', 'Succeeded', 'Failed', 'Skipped')]
        [string]$Status,

        [string]$Message,

        [System.Collections.IDictionary]$Parameters = @{}
    )

    try {
        $logPath = Get-RemoteMgmtLogPath
        $logDirectory = [System.IO.Path]::GetDirectoryName($logPath)
        if (-not [string]::IsNullOrWhiteSpace($logDirectory)) {
            [System.IO.Directory]::CreateDirectory($logDirectory) | Out-Null
        }

        $timestamp = [DateTimeOffset]::Now
        $entry = [ordered]@{
            Timestamp    = $timestamp.ToString('o')
            TimestampUtc = $timestamp.UtcDateTime.ToString('o')
            Account      = Get-RemoteMgmtScriptLogAccount
            OperationId  = $OperationId
            Function     = $FunctionName
            ComputerName = $ComputerName
            Target       = $ComputerName
            Parameters   = $Parameters
            Status       = $Status
            Message      = $Message
        }
        $line = ($entry | ConvertTo-Json -Compress) + [Environment]::NewLine

        [System.Threading.Monitor]::Enter($script:RemoteMgmtScriptLogLock)
        try {
            [System.IO.File]::AppendAllText(
                $logPath,
                $line,
                ([System.Text.UTF8Encoding]::new($false))
            )
        }
        finally {
            [System.Threading.Monitor]::Exit($script:RemoteMgmtScriptLogLock)
        }
    }
    catch {
        Write-Warning "Не удалось записать журнал remote-mgmt: $_"
    }
}

function Get-UpdateKbNumber {
    param (
        [Parameter(Mandatory)]
        [string]$Path
    )

    if ($Path -match '(?i)kb(\d{6,8})') {
        return "KB$($Matches[1])"
    }

    return $null
}
