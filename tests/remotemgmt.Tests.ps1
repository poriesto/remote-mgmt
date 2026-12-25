#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '../remotemgmt.psm1'
    Import-Module -Name $modulePath -Force
    . (Join-Path $PSScriptRoot '../RemoteMgmt.ScriptHelpers.ps1')
}

Describe 'remotemgmt module exports' {
    It 'exports all documented public management functions' {
        $expectedFunctions = @(
            'Copy-ToRemotePC'
            'Copy-ToRemotePCWithSession'
            'Get-LocalAdmin'
            'Get-LocalFile'
            'Start-RemoteProgram'
            'Get-WinBuild'
            'Get-EventLogRemotePC'
            'Get-InstalledWindowsUpdate'
            'Install-WindowsUpdateOnRemotePC'
            'Start-WsusAgent'
            'Install-MsiOnRemotePC'
            'Install-ExeOnRemotePC'
            'Find-KBOnRemotePC'
            'Remove-AppOnRemotePC'
            'Get-AppFromRemotePC'
            'Disable-ServiceOnRemotePC'
            'Start-ServiceOnRemotePC'
            'Enable-ServiceOnRemotePC'
            'Set-ServiceStartupTypeOnRemotePC'
            'Get-ServiceStartupTypeOnRemotePC'
            'Get-ServiceStatusOnRemotePC'
            'Repair-Winrm'
            'Disable-WindowsFirewallOnRemotePC'
            'Enable-WindowsFirewallOnRemotePC'
            'Enable-RemoteRegistryOnRemotePC'
            'Disable-RemoteRegistryOnRemotePC'
            'Get-RemoteMgmtLog'
        )

        $actualFunctions = (Get-Command -Module remotemgmt -CommandType Function).Name
        $actualFunctions | Should -HaveCount $expectedFunctions.Count
        foreach ($functionName in $expectedFunctions) {
            $actualFunctions | Should -Contain $functionName
        }
        $actualFunctions | Should -Not -Contain 'Find-PCbyUser'
        $actualFunctions | Should -Not -Contain 'Find-PCbyUserInDescription'
    }
}

Describe 'remote operation logging' {
    It 'logs operation start and success or failure for public functions' {
        $originalLogPath = $env:REMOTEMGMT_LOG_PATH
        $env:REMOTEMGMT_LOG_PATH = Join-Path $TestDrive 'remote-mgmt.jsonl'
        Mock -ModuleName remotemgmt Invoke-Command {
            if ($ComputerName -eq 'offline-pc') {
                throw 'computer is unavailable'
            }
            [pscustomobject]@{ ProductName = 'Windows' }
        }

        try {
            $success = Get-WinBuild -ComputerName 'pc01'
            $failure = Get-WinBuild -ComputerName 'offline-pc'

            $success.ProductName | Should -Be 'Windows'
            $failure | Should -Be $false
            $entries = @(Get-Content -LiteralPath $env:REMOTEMGMT_LOG_PATH | ForEach-Object { ConvertFrom-Json $_ })
            $entries | Should -HaveCount 4
            $entries[0].Status | Should -Be 'Started'
            $entries[1].Status | Should -Be 'Succeeded'
            $entries[2].Status | Should -Be 'Started'
            $entries[3].Status | Should -Be 'Failed'
            $entries[3].ComputerName | Should -Be 'offline-pc'
            $entries[3].Parameters.ComputerName | Should -Be 'offline-pc'
            $entries[2].OperationId | Should -Be $entries[3].OperationId
            $entries[0].Account | Should -Not -BeNullOrEmpty
            $timestamp = [DateTimeOffset]$entries[0].Timestamp
            $timestamp.Offset |
                Should -Be ([TimeZoneInfo]::Local.GetUtcOffset([DateTime]::Now))
            $timestamp.UtcTicks |
                Should -Be (([DateTimeOffset]$entries[0].TimestampUtc).UtcTicks)
        }
        finally {
            if ($null -eq $originalLogPath) {
                Remove-Item Env:REMOTEMGMT_LOG_PATH -ErrorAction SilentlyContinue
            }
            else {
                $env:REMOTEMGMT_LOG_PATH = $originalLogPath
            }
        }
    }

    It 'logs a structured update failure with its status message' {
        $originalLogPath = $env:REMOTEMGMT_LOG_PATH
        $env:REMOTEMGMT_LOG_PATH = Join-Path $TestDrive 'remote-mgmt-failure.jsonl'

        try {
            Mock -ModuleName remotemgmt Test-Path { $true }
            Mock -ModuleName remotemgmt New-PSSession { throw 'no session' }

            $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\fix.msu' -WarningAction SilentlyContinue

            $result.Status | Should -Be 'Failed'

            $entries = @(
                Get-Content -LiteralPath $env:REMOTEMGMT_LOG_PATH | ForEach-Object { ConvertFrom-Json $_ }
            )
            $entries | Should -HaveCount 2
            $entries[0].Status | Should -Be 'Started'
            $entries[1].Status | Should -Be 'Failed'
            $entries[1].Message | Should -Match 'no session'
        }
        finally {
            if ($null -eq $originalLogPath) {
                Remove-Item Env:REMOTEMGMT_LOG_PATH -ErrorAction SilentlyContinue
            }
            else {
                $env:REMOTEMGMT_LOG_PATH = $originalLogPath
            }
        }
    }

    It 'writes local timestamps and the executing account from script helpers' {
        $originalLogPath = $env:REMOTEMGMT_LOG_PATH
        $env:REMOTEMGMT_LOG_PATH = Join-Path $TestDrive 'script-helper-log.jsonl'

        try {
            Write-RemoteMgmtScriptLog -OperationId 'script-op' -FunctionName 'Example-Action' -Status Started
            $entry = Get-Content -LiteralPath $env:REMOTEMGMT_LOG_PATH | ConvertFrom-Json

            $entry.Account | Should -Not -BeNullOrEmpty
            $timestamp = [DateTimeOffset]$entry.Timestamp
            $timestamp.Offset |
                Should -Be ([TimeZoneInfo]::Local.GetUtcOffset([DateTime]::Now))
            $timestamp.UtcTicks |
                Should -Be (([DateTimeOffset]$entry.TimestampUtc).UtcTicks)
        }
        finally {
            if ($null -eq $originalLogPath) {
                Remove-Item Env:REMOTEMGMT_LOG_PATH -ErrorAction SilentlyContinue
            }
            else {
                $env:REMOTEMGMT_LOG_PATH = $originalLogPath
            }
        }
    }

    It 'supports skipped script log entries and filtering' {
        $originalLogPath = $env:REMOTEMGMT_LOG_PATH
        $env:REMOTEMGMT_LOG_PATH = Join-Path $TestDrive 'script-helper-skipped.jsonl'

        try {
            Write-RemoteMgmtScriptLog -OperationId 'script-op' -FunctionName 'Example-Action' `
                -Status Skipped -Message 'Skipped by ShouldProcess.'

            $entry = Get-RemoteMgmtLog -Status Skipped
            $entry.Status | Should -Be 'Skipped'
            $entry.Message | Should -Be 'Skipped by ShouldProcess.'
        }
        finally {
            if ($null -eq $originalLogPath) {
                Remove-Item Env:REMOTEMGMT_LOG_PATH -ErrorAction SilentlyContinue
            }
            else {
                $env:REMOTEMGMT_LOG_PATH = $originalLogPath
            }
        }
    }
}

Describe 'Get-RemoteMgmtLog' {
    It 'reads current and legacy entries and applies metadata and time filters' {
        $path = Join-Path $TestDrive 'reader-log.jsonl'
        $now = [DateTimeOffset]::Now
        $entries = @(
            [pscustomobject]@{
                Timestamp = $now.AddMinutes(-20).ToString('o')
                TimestampUtc = $now.AddMinutes(-20).UtcDateTime.ToString('o')
                Account = 'DOMAIN\alice'
                Function = 'Get-WinBuild'
                ComputerName = 'pc01'
                Status = 'Failed'
            }
            [pscustomobject]@{
                TimestampUtc = $now.AddDays(-1).UtcDateTime.ToString('o')
                Function = 'Get-WinBuild'
                ComputerName = 'pc02'
                Status = 'Succeeded'
            }
        )
        [System.IO.File]::WriteAllLines(
            $path,
            @($entries | ForEach-Object { $_ | ConvertTo-Json -Compress }),
            [System.Text.UTF8Encoding]::new($false)
        )

        $allEntries = @(Get-RemoteMgmtLog -LogPath $path)
        $filtered = @(
            Get-RemoteMgmtLog -LogPath $path -From $now.AddHours(-1) -Status Failed `
                -FunctionName 'winbuild' -ComputerName 'PC' -Account 'ALICE'
        )

        $allEntries | Should -HaveCount 2
        ([DateTimeOffset]$allEntries[1].Timestamp).Offset |
            Should -Be ([TimeZoneInfo]::Local.GetUtcOffset([DateTime]::Now))
        $filtered | Should -HaveCount 1
        $filtered[0].ComputerName | Should -Be 'pc01'
    }

    It 'reports malformed JSON with the source line number' {
        $path = Join-Path $TestDrive 'invalid-log.jsonl'
        [System.IO.File]::WriteAllText($path, '{invalid json')

        { Get-RemoteMgmtLog -LogPath $path } | Should -Throw '*line 1*'
    }
}

Describe 'Install-WindowsUpdateOnRemotePC' {
    BeforeEach {
        Mock -ModuleName remotemgmt Test-Path { $true }
        Mock -ModuleName remotemgmt Open-RemoteSession { 'session' }
        Mock -ModuleName remotemgmt Get-RemoteTempPath { 'C:\Windows\Temp\update.msu' }
        Mock -ModuleName remotemgmt Copy-UpdateFileToRemotePC {}
        Mock -ModuleName remotemgmt Remove-RemoteTempFile {}
        Mock -ModuleName remotemgmt Close-RemoteSession {}
        Mock -ModuleName remotemgmt Invoke-RemoteMsuExtractAndCabInstall {
            [pscustomobject]@{ ExitCode = 0; TimedOut = $false; Installer = 'dism.exe' }
        }
    }

    It 'copies the update through the WinRM session and returns a structured result' {
        Mock -ModuleName remotemgmt Test-RemoteHotfixInstalled { $true }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\KB5044284.msu'

        $result.ComputerName | Should -Be 'pc01'
        $result.UpdatePath | Should -Be 'C:\Updates\KB5044284.msu'
        $result.Status | Should -Be 'Installed'
        $result.Success | Should -Be $true
        $result.ExitCode | Should -Be 0
        $result.NeedsReboot | Should -Be $false
        $result.Verified | Should -Be $true

        Should -Invoke -CommandName Open-RemoteSession -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $ComputerName -eq 'pc01'
        }
        Should -Invoke -CommandName Get-RemoteTempPath -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $FileName -like '*_KB5044284.msu'
        }
        Should -Invoke -CommandName Copy-UpdateFileToRemotePC -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $SourcePath -eq 'C:\Updates\KB5044284.msu' -and
            $DestinationPath -eq 'C:\Windows\Temp\update.msu'
        }
        Should -Invoke -CommandName Invoke-RemoteMsuExtractAndCabInstall -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $RemotePath -eq 'C:\Windows\Temp\update.msu' -and
            $TimeoutSeconds -eq 1800
        }
        Should -Invoke -CommandName Test-RemoteHotfixInstalled -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $Kb -eq 'KB5044284'
        }
        Should -Invoke -CommandName Remove-RemoteTempFile -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $RemotePath -eq 'C:\Windows\Temp\update.msu'
        }
        Should -Invoke -CommandName Close-RemoteSession -ModuleName remotemgmt -Times 1 -Exactly
    }

    It 'uses the requested timeout for the extraction and installation workflow' {
        $null = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\fix.msu' `
            -TimeoutSeconds 60 -SkipVerification

        Should -Invoke -CommandName Invoke-RemoteMsuExtractAndCabInstall -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $TimeoutSeconds -eq 60
        }
    }

    It 'reports a required reboot for exit code 3010' {
        Mock -ModuleName remotemgmt Invoke-RemoteMsuExtractAndCabInstall {
            [pscustomobject]@{ ExitCode = 3010; TimedOut = $false; Installer = 'dism.exe' }
        }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\fix.msu'

        $result.Status | Should -Be 'RebootRequired'
        $result.NeedsReboot | Should -Be $true
        $result.Success | Should -Be $true
        $result.ExitCode | Should -Be 3010
    }

    It 'treats an already installed update as success' {
        Mock -ModuleName remotemgmt Invoke-RemoteMsuExtractAndCabInstall {
            [pscustomobject]@{ ExitCode = 2359302; TimedOut = $false; Installer = 'dism.exe' }
        }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\fix.msu'

        $result.Status | Should -Be 'AlreadyInstalled'
        $result.Success | Should -Be $true
        $result.NeedsReboot | Should -Be $false
    }

    It 'decodes a DISM HRESULT reported as a negative process exit code' {
        Mock -ModuleName remotemgmt Invoke-RemoteMsuExtractAndCabInstall {
            [pscustomobject]@{ ExitCode = -2145124329; TimedOut = $false; Installer = 'dism.exe' }
        }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\fix.msu'

        $result.Status | Should -Be 'NotApplicable'
        $result.Success | Should -Be $false
        $result.Message | Should -Match '0x80240017'
        Should -Invoke -CommandName Invoke-RemoteMsuExtractAndCabInstall -ModuleName remotemgmt -Times 1 -Exactly
    }

    It 'reports access denied with WinRM administrator guidance for HRESULT 0x80070005' {
        Mock -ModuleName remotemgmt Invoke-RemoteMsuExtractAndCabInstall {
            [pscustomobject]@{ ExitCode = -2147024891; TimedOut = $false; Installer = 'dism.exe' }
        }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\KB5136490.msu' `
            -WarningAction SilentlyContinue

        $result.Status | Should -Be 'AccessDenied'
        $result.ExitCode | Should -Be -2147024891
        $result.Message | Should -Match '0x80070005'
        $result.Message | Should -Match 'локальной группе Administrators'
    }

    It 'recognizes the unsigned decimal form 2147942405 as access denied' {
        Mock -ModuleName remotemgmt Invoke-RemoteMsuExtractAndCabInstall {
            [pscustomobject]@{ ExitCode = 2147942405; TimedOut = $false; Installer = 'dism.exe' }
        }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\KB5136490.msu' `
            -WarningAction SilentlyContinue

        $result.Status | Should -Be 'AccessDenied'
        $result.ExitCode | Should -Be 2147942405
        $result.Message | Should -Match '0x80070005'
        $result.Message | Should -Match 'dism.exe'
    }

    It 'classifies an access-denied exception from the remote installer' {
        Mock -ModuleName remotemgmt Invoke-RemoteMsuExtractAndCabInstall {
            throw [System.UnauthorizedAccessException]::new('Access is denied')
        }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\KB5136490.msu' `
            -WarningAction SilentlyContinue

        $result.Status | Should -Be 'AccessDenied'
        $result.Message | Should -Match '0x80070005'
        $result.Message | Should -Match 'WinRM'
    }

    It 'reports a failed installer exit code' {
        Mock -ModuleName remotemgmt Invoke-RemoteMsuExtractAndCabInstall {
            [pscustomobject]@{ ExitCode = 87; TimedOut = $false; Installer = 'dism.exe' }
        }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\fix.msu' -WarningAction SilentlyContinue

        $result.Status | Should -Be 'Failed'
        $result.Success | Should -Be $false
        $result.Message | Should -Match '87'
    }

    It 'stops a hung installer when the timeout expires' {
        Mock -ModuleName remotemgmt Invoke-RemoteMsuExtractAndCabInstall {
            [pscustomobject]@{ ExitCode = -1; TimedOut = $true; Installer = 'dism.exe' }
        }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\fix.msu' -WarningAction SilentlyContinue

        $result.Status | Should -Be 'Timeout'
        $result.Success | Should -Be $false
        $result.ExitCode | Should -Be -1
        $result.Message | Should -Match 'таймаут'
    }

    It 'cleans up the remote file and session when installation fails' {
        Mock -ModuleName remotemgmt Invoke-RemoteMsuExtractAndCabInstall { throw 'installer crashed' }

        $null = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\fix.msu' -WarningAction SilentlyContinue

        Should -Invoke -CommandName Remove-RemoteTempFile -ModuleName remotemgmt -Times 1 -Exactly
        Should -Invoke -CommandName Close-RemoteSession -ModuleName remotemgmt -Times 1 -Exactly
    }

    It 'fails fast when the update file is missing' {
        Mock -ModuleName remotemgmt Test-Path { $false }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\missing.msu' -WarningAction SilentlyContinue

        $result.Status | Should -Be 'Failed'
        $result.Success | Should -Be $false
        $result.Message | Should -Match 'не найден'
        Should -Invoke -CommandName Open-RemoteSession -ModuleName remotemgmt -Times 0 -Exactly
        Should -Invoke -CommandName Copy-UpdateFileToRemotePC -ModuleName remotemgmt -Times 0 -Exactly
    }

    It 'rejects files that are not .msu' {
        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\fix.cab' -WarningAction SilentlyContinue

        $result.Status | Should -Be 'Failed'
        $result.Message | Should -Match '\.msu'
        Should -Invoke -CommandName Open-RemoteSession -ModuleName remotemgmt -Times 0 -Exactly
    }

    It 'reports a failure when the remoting session cannot be opened' {
        Mock -ModuleName remotemgmt Open-RemoteSession { throw 'no session' }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\fix.msu' -WarningAction SilentlyContinue

        $result.Status | Should -Be 'Failed'
        $result.Message | Should -Match 'no session'
        Should -Invoke -CommandName Copy-UpdateFileToRemotePC -ModuleName remotemgmt -Times 0 -Exactly
        Should -Invoke -CommandName Close-RemoteSession -ModuleName remotemgmt -Times 0 -Exactly
    }

    It 'flags the update as unverified when Get-HotFix does not list the KB' {
        Mock -ModuleName remotemgmt Invoke-RemoteMsuExtractAndCabInstall {
            [pscustomobject]@{ ExitCode = 0; TimedOut = $false; Installer = 'dism.exe' }
        }
        Mock -ModuleName remotemgmt Test-RemoteHotfixInstalled { $false }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\KB5044284.msu'

        $result.Status | Should -Be 'Installed'
        $result.Verified | Should -Be $false
        $result.Message | Should -Match 'не найден в Get-HotFix'
    }

    It 'skips verification when -SkipVerification is used' {
        Mock -ModuleName remotemgmt Invoke-RemoteMsuExtractAndCabInstall {
            [pscustomobject]@{ ExitCode = 0; TimedOut = $false; Installer = 'dism.exe' }
        }
        Mock -ModuleName remotemgmt Test-RemoteHotfixInstalled { $true }

        $result = Install-WindowsUpdateOnRemotePC -ComputerName 'pc01' -UpdatePath 'C:\Updates\KB5044284.msu' -SkipVerification

        $result.Verified | Should -BeNullOrEmpty
        Should -Invoke -CommandName Test-RemoteHotfixInstalled -ModuleName remotemgmt -Times 0 -Exactly
    }
}

Describe 'remote CAB update installation' {
    It 'extracts the MSU before installing the resulting CAB files' {
        $module = Get-Module -Name remotemgmt
        $workflowDefinition = & $module {
            (Get-Command -Name Invoke-RemoteMsuExtractAndCabInstall -CommandType Function).Definition
        }

        $extractPosition = $workflowDefinition.IndexOf('Invoke-RemoteMsuExtract')
        $enumeratePosition = $workflowDefinition.IndexOf('Get-ChildItem')
        $installPosition = $workflowDefinition.IndexOf('Invoke-RemoteCabInstall')

        $extractPosition | Should -BeGreaterThan -1
        $enumeratePosition | Should -BeGreaterThan $extractPosition
        $installPosition | Should -BeGreaterThan $enumeratePosition
        $workflowDefinition | Should -Match 'Remove-RemoteTempFile'
    }

    It 'uses expand -f:* to extract the MSU contents' {
        $module = Get-Module -Name remotemgmt
        $extractorDefinition = & $module {
            (Get-Command -Name Invoke-RemoteMsuExtract -CommandType Function).Definition
        }

        $extractorDefinition | Should -Match "'-f:\*'"
        $extractorDefinition | Should -Match "System32\\expand\.exe"
        $extractorDefinition | Should -Match 'WaitForExit\(\$TimeoutMs\)'
    }

    It 'builds a quoted DISM PackagePath command with a bounded wait' {
        $module = Get-Module -Name remotemgmt
        $helperDefinition = & $module {
            (Get-Command -Name Invoke-RemoteCabInstall -CommandType Function).Definition
        }

        $helperDefinition | Should -Match '/PackagePath:'
        $helperDefinition | Should -Match 'WaitForExit\(\$TimeoutMs\)'
        $helperDefinition | Should -Match '\$TimeoutSeconds \* 1000'
        $helperDefinition | Should -Match 'Installer = ''dism\.exe'''
    }
}

Describe 'Start-WsusAgent' {
    It 'starts the WSUS update scan remotely' {
        Mock -ModuleName remotemgmt Invoke-Command {}

        $result = Start-WsusAgent -ComputerName 'pc01'

        $result | Should -Be $true
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $ComputerName -eq 'pc01' -and $ErrorAction -eq 'Stop'
        }
    }

    It 'returns false when the remote WSUS scan cannot be started' {
        Mock -ModuleName remotemgmt Invoke-Command { throw 'remote failure' }

        $result = Start-WsusAgent -ComputerName 'pc01'

        $result | Should -Be $false
    }
}

Describe 'Copy-ToRemotePC' {
    It 'copies the source file to the computer share' {
        Mock -ModuleName remotemgmt Copy-Item {}

        $result = Copy-ToRemotePC -ComputerName 'pc01' -SourcePath 'C:\build\app.msi' -RemotePath 'C$\Temp\app.msi'

        $result | Should -BeNullOrEmpty
        Should -Invoke -CommandName Copy-Item -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $Path -eq 'C:\build\app.msi' -and
            $Destination -eq '\\pc01\C$\Temp\app.msi'
        }
    }

    It 'returns false when copying fails' {
        Mock -ModuleName remotemgmt Copy-Item { throw 'copy failed' }

        $result = Copy-ToRemotePC -ComputerName 'pc01' -SourcePath 'C:\missing.msi' -RemotePath 'C$\Temp\missing.msi'

        $result | Should -Be $false
    }
}

Describe 'Copy-ToRemotePCWithSession' {
    It 'uses a PSSession for copying and closes it after the operation' {
        $module = Get-Module -Name remotemgmt
        $definition = & $module {
            $script:RemoteMgmtImplementations['Copy-ToRemotePCWithSession'].Ast.Extent.Text
        }

        $definition | Should -Match 'New-PSSession'
        $definition | Should -Match 'Copy-Item'
        $definition | Should -Match '-ToSession \$session'
        $definition | Should -Match 'Remove-PSSession'
    }

    It 'creates the session with the requested computer name' {
        Mock -ModuleName remotemgmt New-PSSession { throw 'no session' }
        Mock -ModuleName remotemgmt Copy-Item {}
        Mock -ModuleName remotemgmt Remove-PSSession {}

        $result = Copy-ToRemotePCWithSession -ComputerName 'offline-pc' `
            -SourcePath 'C:\build\app.msi' -RemotePath 'C:\Temp\app.msi'

        $result | Should -Be $false
        Should -Invoke -CommandName New-PSSession -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $ComputerName -eq 'offline-pc'
        }
        Should -Invoke -CommandName Copy-Item -ModuleName remotemgmt -Times 0 -Exactly
        Should -Invoke -CommandName Remove-PSSession -ModuleName remotemgmt -Times 0 -Exactly
    }
}

Describe 'Get-LocalAdmin' {
    It 'returns remote local administrators when the computer is reachable' {
        Mock -ModuleName remotemgmt Test-Connection { $true }
        Mock -ModuleName remotemgmt Invoke-Command { [pscustomobject]@{ Name = 'Administrators' } }

        $result = Get-LocalAdmin -ComputerName 'pc01'

        $result.Name | Should -Be 'Administrators'
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'pc01' }
    }

    It 'returns false and does not invoke remotely when the computer is unreachable' {
        Mock -ModuleName remotemgmt Test-Connection { $false }
        Mock -ModuleName remotemgmt Invoke-Command {}

        $result = Get-LocalAdmin -ComputerName 'pc01'

        $result | Should -Be $false
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 0 -Exactly
    }

    It 'returns false when the remote command fails' {
        Mock -ModuleName remotemgmt Test-Connection { $true }
        Mock -ModuleName remotemgmt Invoke-Command { throw 'remote failure' }

        $result = Get-LocalAdmin -ComputerName 'pc01'

        $result | Should -Be $false
    }
}

Describe 'Get-LocalFile' {
    It 'returns file version information from the remote computer' {
        Mock -ModuleName remotemgmt Invoke-Command { [pscustomobject]@{ FileVersion = '1.2.3' } }

        $result = Get-LocalFile -ComputerName 'pc01' -File 'C:\app\app.exe'

        $result.FileVersion | Should -Be '1.2.3'
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'pc01' }
    }

    It 'returns false when the remote file lookup fails' {
        Mock -ModuleName remotemgmt Invoke-Command { throw 'file not found' }

        $result = Get-LocalFile -ComputerName 'pc01' -File 'C:\missing.exe'

        $result | Should -Be $false
    }
}

Describe 'Start-RemoteProgram' {
    It 'returns the remote process result' {
        Mock -ModuleName remotemgmt Invoke-Command { 'started' }

        $result = Start-RemoteProgram -ComputerName 'pc01' -AppPath 'C:\app\app.exe' -ArgumentList '/quiet'

        $result | Should -Be 'started'
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'pc01' }
    }

    It 'returns false when starting the remote program fails' {
        Mock -ModuleName remotemgmt Invoke-Command { throw 'start failed' }

        $result = Start-RemoteProgram -ComputerName 'pc01' -AppPath 'C:\missing.exe' -ArgumentList ''

        $result | Should -Be $false
    }
}

Describe 'Get-WinBuild' {
    It 'returns Windows product and build information' {
        Mock -ModuleName remotemgmt Invoke-Command {
            [pscustomobject]@{ ProductName = 'Windows'; DisplayVersion = '23H2'; ReleaseId = '2009'; UBR = 1000 }
        }

        $result = Get-WinBuild -ComputerName 'pc01'

        $result.ProductName | Should -Be 'Windows'
        $result.DisplayVersion | Should -Be '23H2'
        $result.ReleaseId | Should -Be '2009'
        $result.UBR | Should -Be 1000
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'pc01' }
    }

    It 'returns false when querying the remote registry fails' {
        Mock -ModuleName remotemgmt Invoke-Command { throw 'registry unavailable' }

        $result = Get-WinBuild -ComputerName 'pc01'

        $result | Should -Be $false
    }
}

Describe 'Get-InstalledWindowsUpdate' {
    It 'returns the update list produced by the remote command' {
        Mock -ModuleName remotemgmt Invoke-Command {
            [pscustomobject]@{ Name = 'Cumulative Update for Windows' }
            [pscustomobject]@{ Name = '.NET Runtime' }
        }

        $result = @(Get-InstalledWindowsUpdate -ComputerName 'pc01')

        $result | Should -HaveCount 2
        $result[0].Name | Should -Be 'Cumulative Update for Windows'
        $result[1].Name | Should -Be '.NET Runtime'
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'pc01' }
    }

    It 'returns false when querying remote updates fails' {
        Mock -ModuleName remotemgmt Invoke-Command { throw 'package provider unavailable' }

        $result = Get-InstalledWindowsUpdate -ComputerName 'pc01'

        $result | Should -Be $false
    }
}

Describe 'Install-MsiOnRemotePC' {
    It 'installs the MSI when the computer is reachable' {
        Mock -ModuleName remotemgmt Test-Connection { $true }
        Mock -ModuleName remotemgmt Invoke-Command {}

        $result = Install-MsiOnRemotePC -ComputerName 'pc01' -MsiPath 'C:\Temp\app.msi' -MsiArgs ' /quiet'

        $result | Should -Be $true
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $ComputerName -eq 'pc01' -and $ErrorAction -eq 'Stop'
        }
    }

    It 'returns false and skips installation when the computer is unreachable' {
        Mock -ModuleName remotemgmt Test-Connection { $false }
        Mock -ModuleName remotemgmt Invoke-Command {}

        $result = Install-MsiOnRemotePC -ComputerName 'pc01' -MsiPath 'C:\Temp\app.msi' -MsiArgs ' /quiet'

        $result | Should -Be $false
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 0 -Exactly
    }

    It 'returns false when the remote installation fails' {
        Mock -ModuleName remotemgmt Test-Connection { $true }
        Mock -ModuleName remotemgmt Invoke-Command { throw 'installation failed' }

        $result = Install-MsiOnRemotePC -ComputerName 'pc01' -MsiPath 'C:\Temp\app.msi' -MsiArgs ' /quiet'

        $result | Should -Be $false
    }

    It 'passes the MSI path, arguments and timeout to the remote installer' {
        Mock -ModuleName remotemgmt Test-Connection { $true }
        Mock -ModuleName remotemgmt Invoke-Command {}

        $null = Install-MsiOnRemotePC -ComputerName 'pc01' -MsiPath 'D:\Packages\app.msi' `
            -MsiArgs '/quiet /norestart' -TimeoutSeconds 600

        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $ArgumentList[0] -eq 'D:\Packages\app.msi' -and
            $ArgumentList[1] -eq '/quiet /norestart' -and
            $ArgumentList[2] -eq 600
        }
        Should -Invoke -CommandName Test-Connection -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $ComputerName -eq 'pc01' -and $Quiet -eq $true
        }
    }
}

Describe 'Install-ExeOnRemotePC' {
    It 'copies and runs the EXE installer and returns its exit code' {
        $exePath = Join-Path $TestDrive 'setup.exe'
        Set-Content -LiteralPath $exePath -Value 'test'
        Mock -ModuleName remotemgmt Open-RemoteSession { 'session' }
        Mock -ModuleName remotemgmt Get-RemoteTempPath { 'C:\Windows\Temp\setup-guid.exe' }
        Mock -ModuleName remotemgmt Copy-UpdateFileToRemotePC {}
        Mock -ModuleName remotemgmt Invoke-RemoteExeInstaller { [pscustomobject]@{ ExitCode = 0 } }
        Mock -ModuleName remotemgmt Remove-RemoteExeInstaller {}
        Mock -ModuleName remotemgmt Close-RemoteSession {}

        $result = Install-ExeOnRemotePC -ComputerName 'pc01' -ExePath $exePath `
            -ExeArgs '/quiet /norestart' -TimeoutSeconds 600

        $result.Status | Should -Be 'Installed'
        $result.Success | Should -BeTrue
        $result.ExitCode | Should -Be 0
        Should -Invoke -CommandName Open-RemoteSession -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $ComputerName -eq 'pc01'
        }
        Should -Invoke -CommandName Copy-UpdateFileToRemotePC -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $SourcePath -eq $exePath -and
            $DestinationPath -eq 'C:\Windows\Temp\setup-guid.exe'
        }
        Should -Invoke -CommandName Invoke-RemoteExeInstaller -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $RemotePath -eq 'C:\Windows\Temp\setup-guid.exe' -and
            $ExeArgs -eq '/quiet /norestart' -and
            $TimeoutSeconds -eq 600
        }
        Should -Invoke -CommandName Remove-RemoteExeInstaller -ModuleName remotemgmt -Times 1 -Exactly
        Should -Invoke -CommandName Close-RemoteSession -ModuleName remotemgmt -Times 1 -Exactly
    }

    It 'reports installer failure when the EXE returns an unsuccessful exit code' {
        $exePath = Join-Path $TestDrive 'failed-setup.exe'
        Set-Content -LiteralPath $exePath -Value 'test'
        Mock -ModuleName remotemgmt Open-RemoteSession { 'session' }
        Mock -ModuleName remotemgmt Get-RemoteTempPath { 'C:\Windows\Temp\failed-setup-guid.exe' }
        Mock -ModuleName remotemgmt Copy-UpdateFileToRemotePC {}
        Mock -ModuleName remotemgmt Invoke-RemoteExeInstaller { [pscustomobject]@{ ExitCode = 5 } }
        Mock -ModuleName remotemgmt Remove-RemoteExeInstaller {}
        Mock -ModuleName remotemgmt Close-RemoteSession {}

        $result = Install-ExeOnRemotePC -ComputerName 'pc01' -ExePath $exePath

        $result.Status | Should -Be 'Failed'
        $result.Success | Should -BeFalse
        $result.ExitCode | Should -Be 5
    }

    It 'runs the remote EXE installer with a bounded wait and cleans it up' {
        $module = Get-Module -Name remotemgmt
        $installerDefinition = & $module {
            $script:RemoteMgmtImplementations['Install-ExeOnRemotePC'].Ast.Extent.Text
        }
        $remoteInstallerDefinition = & $module {
            (Get-Command Invoke-RemoteExeInstaller -CommandType Function).ScriptBlock.Ast.Extent.Text
        }
        $cleanupDefinition = & $module {
            (Get-Command Remove-RemoteExeInstaller -CommandType Function).ScriptBlock.Ast.Extent.Text
        }

        $installerDefinition | Should -Match 'Invoke-RemoteExeInstaller'
        $remoteInstallerDefinition | Should -Match 'Start-Process'
        $remoteInstallerDefinition | Should -Match 'WaitForExit'
        $remoteInstallerDefinition | Should -Match 'Timeout'
        $cleanupDefinition | Should -Match 'Remove-Item'
        $cleanupDefinition | Should -Match 'ErrorAction Stop'
    }

    It 'does not open a remote session when the local installer is missing' {
        Mock -ModuleName remotemgmt Open-RemoteSession {}

        $result = Install-ExeOnRemotePC -ComputerName 'pc01' -ExePath (Join-Path $TestDrive 'missing.exe')

        $result.Status | Should -Be 'Failed'
        $result.Success | Should -BeFalse
        Should -Invoke -CommandName Open-RemoteSession -ModuleName remotemgmt -Times 0 -Exactly
    }
}

Describe 'deployexeonpc parallel processing' {
    It 'limits concurrent installations and preserves target order' {
        $testScriptDirectory = Join-Path $TestDrive 'parallel-deployment'
        New-Item -Path $testScriptDirectory -ItemType Directory -Force | Out-Null
        $scriptPath = Join-Path $testScriptDirectory 'deployexeonpc.ps1'
        $modulePath = Join-Path $testScriptDirectory 'remotemgmt.psm1'
        $helperPath = Join-Path $testScriptDirectory 'RemoteMgmt.ScriptHelpers.ps1'
        $exePath = Join-Path $testScriptDirectory 'setup.exe'
        $logPath = Join-Path $testScriptDirectory 'deployment.jsonl'
        $whatIfLogPath = Join-Path $testScriptDirectory 'whatif.jsonl'
        $trackerPath = Join-Path $testScriptDirectory 'concurrency.txt'
        $mutexName = 'RemoteMgmt-Test-' + [Guid]::NewGuid().ToString('N')
        $originalLogPath = $env:REMOTEMGMT_LOG_PATH
        $originalTrackerPath = $env:REMOTEMGMT_TEST_TRACKER_PATH
        $originalMutexName = $env:REMOTEMGMT_TEST_MUTEX_NAME

        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../deployexeonpc.ps1') -Destination $scriptPath
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../RemoteMgmt.ScriptHelpers.ps1') -Destination $helperPath
        Set-Content -LiteralPath $exePath -Value 'test'
        Set-Content -LiteralPath $trackerPath -Value "0`n0"
        @'
function Install-ExeOnRemotePC {
    param (
        [string]$ComputerName,
        [string]$ExePath,
        [string]$ExeArgs,
        [int]$TimeoutSeconds
    )

    $mutex = [System.Threading.Mutex]::new($false, $env:REMOTEMGMT_TEST_MUTEX_NAME)
    try {
        $null = $mutex.WaitOne()
        $state = [System.IO.File]::ReadAllText($env:REMOTEMGMT_TEST_TRACKER_PATH) -split "`r?`n"
        $active = [int]$state[0] + 1
        $peak = [Math]::Max([int]$state[1], $active)
        [System.IO.File]::WriteAllText($env:REMOTEMGMT_TEST_TRACKER_PATH, "$active`n$peak")
    }
    finally {
        $mutex.ReleaseMutex()
        $mutex.Dispose()
    }

    Start-Sleep -Milliseconds 300

    $mutex = [System.Threading.Mutex]::new($false, $env:REMOTEMGMT_TEST_MUTEX_NAME)
    try {
        $null = $mutex.WaitOne()
        $state = [System.IO.File]::ReadAllText($env:REMOTEMGMT_TEST_TRACKER_PATH) -split "`r?`n"
        $active = [int]$state[0] - 1
        [System.IO.File]::WriteAllText($env:REMOTEMGMT_TEST_TRACKER_PATH, "$active`n$($state[1])")
    }
    finally {
        $mutex.ReleaseMutex()
        $mutex.Dispose()
    }

    [pscustomobject]@{
        ComputerName = $ComputerName
        ExePath      = $ExePath
        Status       = 'Installed'
        Success      = $true
        ExitCode     = 0
        NeedsReboot  = $false
        Message      = "Installed on $ComputerName."
    }
}

Export-ModuleMember -Function Install-ExeOnRemotePC
'@ | Set-Content -LiteralPath $modulePath

        $env:REMOTEMGMT_TEST_TRACKER_PATH = $trackerPath
        $env:REMOTEMGMT_TEST_MUTEX_NAME = $mutexName

        try {
            $results = @(
                & $scriptPath -ExePath $exePath -ComputerName @('pc01', 'pc02', 'pc03', 'pc04') `
                    -ThrottleLimit 2 -LogPath $logPath
            )
            $tracker = [System.IO.File]::ReadAllText($trackerPath) -split "`r?`n"
            $entries = @(Get-Content -LiteralPath $logPath | ForEach-Object { ConvertFrom-Json $_ })

            $results | Should -HaveCount 4
            ($results.ComputerName -join ',') | Should -Be 'pc01,pc02,pc03,pc04'
            ($results | Where-Object { -not $_.Success }) | Should -BeNullOrEmpty
            [int]$tracker[1] | Should -Be 2
            @($entries | Where-Object { $_.Status -eq 'Started' -and $_.ComputerName }).Count |
                Should -Be 4
            @($entries | Where-Object { $_.Status -eq 'Succeeded' -and $_.ComputerName }).Count |
                Should -Be 4
            @($entries | Where-Object { $_.Status -eq 'Succeeded' -and -not $_.ComputerName }).Count |
                Should -Be 1
            $entries[1].Parameters.ThrottleLimit | Should -Be 2

            $whatIfResults = @(
                & $scriptPath -ExePath $exePath -ComputerName @('pc01', 'pc02') `
                    -ThrottleLimit 2 -LogPath $whatIfLogPath -WhatIf
            )
            $trackerAfterWhatIf = [System.IO.File]::ReadAllText($trackerPath) -split "`r?`n"
            $whatIfEntries = @(
                Get-Content -LiteralPath $whatIfLogPath | ForEach-Object { ConvertFrom-Json $_ }
            )
            $whatIfResults | Should -HaveCount 2
            @($whatIfResults | Where-Object { $_.Status -eq 'Skipped' }).Count | Should -Be 2
            [int]$trackerAfterWhatIf[0] | Should -Be 0
            [int]$trackerAfterWhatIf[1] | Should -Be 2
            @($whatIfEntries | Where-Object { $_.Status -eq 'Skipped' }).Count | Should -Be 2
        }
        finally {
            Get-Module | Where-Object { $_.Path -eq $modulePath } |
                Remove-Module -Force -ErrorAction SilentlyContinue
            if ($null -eq $originalLogPath) {
                Remove-Item Env:REMOTEMGMT_LOG_PATH -ErrorAction SilentlyContinue
            }
            else {
                $env:REMOTEMGMT_LOG_PATH = $originalLogPath
            }
            if ($null -eq $originalTrackerPath) {
                Remove-Item Env:REMOTEMGMT_TEST_TRACKER_PATH -ErrorAction SilentlyContinue
            }
            else {
                $env:REMOTEMGMT_TEST_TRACKER_PATH = $originalTrackerPath
            }
            if ($null -eq $originalMutexName) {
                Remove-Item Env:REMOTEMGMT_TEST_MUTEX_NAME -ErrorAction SilentlyContinue
            }
            else {
                $env:REMOTEMGMT_TEST_MUTEX_NAME = $originalMutexName
            }
        }
    }
}

Describe 'Find-KBOnRemotePC' {
    It 'returns the matching hotfix information' {
        Mock -ModuleName remotemgmt Invoke-Command {
            [pscustomobject]@{ HotFixID = 'KB123456'; InstalledOn = [datetime]'2026-01-01' }
        }

        $result = Find-KBOnRemotePC -ComputerName 'pc01' -KB 'KB123456'

        $result.HotFixID | Should -Be 'KB123456'
        $result.InstalledOn | Should -Be ([datetime]'2026-01-01')
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'pc01' }
    }

    It 'returns false when the remote hotfix query fails' {
        Mock -ModuleName remotemgmt Invoke-Command { throw 'hotfix not found' }

        $result = Find-KBOnRemotePC -ComputerName 'pc01' -KB 'KB123456'

        $result | Should -Be $false
    }
}

Describe 'Remove-AppOnRemotePC' {
    It 'removes the application when the computer is reachable' {
        Mock -ModuleName remotemgmt Test-Connection { $true }
        Mock -ModuleName remotemgmt Invoke-Command {}

        $result = Remove-AppOnRemotePC -ComputerName 'pc01' -App 'Example App'

        $result | Should -Be $true
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $ComputerName -eq 'pc01' -and $ErrorAction -eq 'Stop'
        }
    }

    It 'returns false and skips removal when the computer is unreachable' {
        Mock -ModuleName remotemgmt Test-Connection { $false }
        Mock -ModuleName remotemgmt Invoke-Command {}

        $result = Remove-AppOnRemotePC -ComputerName 'pc01' -App 'Example App'

        $result | Should -Be $false
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 0 -Exactly
    }

    It 'returns false when remote removal fails' {
        Mock -ModuleName remotemgmt Test-Connection { $true }
        Mock -ModuleName remotemgmt Invoke-Command { throw 'uninstall failed' }

        $result = Remove-AppOnRemotePC -ComputerName 'pc01' -App 'Example App'

        $result | Should -Be $false
    }
}

Describe 'Get-AppFromRemotePC' {
    It 'returns application name and version when the computer is reachable' {
        Mock -ModuleName remotemgmt Test-Connection { $true }
        Mock -ModuleName remotemgmt Invoke-Command {
            [pscustomobject]@{ Name = 'Example App'; Version = '2.0' }
        }

        $result = Get-AppFromRemotePC -ComputerName 'pc01' -App 'Example App'

        $result.Name | Should -Be 'Example App'
        $result.Version | Should -Be '2.0'
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
            $ComputerName -eq 'pc01' -and $ErrorAction -eq 'Stop'
        }
    }

    It 'returns false and skips the lookup when the computer is unreachable' {
        Mock -ModuleName remotemgmt Test-Connection { $false }
        Mock -ModuleName remotemgmt Invoke-Command {}

        $result = Get-AppFromRemotePC -ComputerName 'pc01' -App 'Example App'

        $result | Should -Be $false
        Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 0 -Exactly
    }

    It 'returns false when the remote application lookup fails' {
        Mock -ModuleName remotemgmt Test-Connection { $true }
        Mock -ModuleName remotemgmt Invoke-Command { throw 'package lookup failed' }

        $result = Get-AppFromRemotePC -ComputerName 'pc01' -App 'Example App'

        $result | Should -Be $false
    }
}

Describe 'Network and service configuration' {
    Describe 'Repair-Winrm' {
        It 'repairs WinRM on the remote computer' {
            Mock -ModuleName remotemgmt Invoke-Command {}

            $result = Repair-Winrm -ComputerName 'pc01'

            $result | Should -Be $true
            Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
                $ComputerName -eq 'pc01' -and $ErrorAction -eq 'Stop'
            }
        }

        It 'returns false when WinRM cannot be repaired' {
            Mock -ModuleName remotemgmt Invoke-Command { throw 'WinRM unavailable' }

            $result = Repair-Winrm -ComputerName 'pc01'

            $result | Should -Be $false
        }
    }

    Describe 'Windows Firewall management' {
        It 'disables the Windows Firewall on the remote computer' {
            Mock -ModuleName remotemgmt Invoke-Command {}

            $result = Disable-WindowsFirewallOnRemotePC -ComputerName 'pc01'

            $result | Should -Be $true
            Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
                $ComputerName -eq 'pc01' -and $ErrorAction -eq 'Stop'
            }
        }

        It 'returns false when the Windows Firewall cannot be disabled' {
            Mock -ModuleName remotemgmt Invoke-Command { throw 'firewall unavailable' }

            $result = Disable-WindowsFirewallOnRemotePC -ComputerName 'pc01'

            $result | Should -Be $false
        }

        It 'enables the Windows Firewall on the remote computer' {
            Mock -ModuleName remotemgmt Invoke-Command {}

            $result = Enable-WindowsFirewallOnRemotePC -ComputerName 'pc01'

            $result | Should -Be $true
            Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
                $ComputerName -eq 'pc01' -and $ErrorAction -eq 'Stop'
            }
        }

        It 'returns false when the Windows Firewall cannot be enabled' {
            Mock -ModuleName remotemgmt Invoke-Command { throw 'firewall unavailable' }

            $result = Enable-WindowsFirewallOnRemotePC -ComputerName 'pc01'

            $result | Should -Be $false
        }
    }

    Describe 'Remote Registry management' {
        It 'enables the Remote Registry service' {
            Mock -ModuleName remotemgmt Invoke-Command {}

            $result = Enable-RemoteRegistryOnRemotePC -ComputerName 'pc01'

            $result | Should -Be $true
            Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
                $ComputerName -eq 'pc01' -and $ErrorAction -eq 'Stop'
            }
        }

        It 'returns false when the Remote Registry service cannot be enabled' {
            Mock -ModuleName remotemgmt Invoke-Command { throw 'Remote Registry unavailable' }

            $result = Enable-RemoteRegistryOnRemotePC -ComputerName 'pc01'

            $result | Should -Be $false
        }

        It 'disables the Remote Registry service' {
            Mock -ModuleName remotemgmt Invoke-Command {}

            $result = Disable-RemoteRegistryOnRemotePC -ComputerName 'pc01'

            $result | Should -Be $true
            Should -Invoke -CommandName Invoke-Command -ModuleName remotemgmt -Times 1 -Exactly -ParameterFilter {
                $ComputerName -eq 'pc01' -and $ErrorAction -eq 'Stop'
            }
        }

        It 'returns false when the Remote Registry service cannot be disabled' {
            Mock -ModuleName remotemgmt Invoke-Command { throw 'Remote Registry unavailable' }

            $result = Disable-RemoteRegistryOnRemotePC -ComputerName 'pc01'

            $result | Should -Be $false
        }
    }
}
