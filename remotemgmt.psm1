<#
.SYNOPSIS
    Модуль для удаленного управления компьютерами и серверами в доменной инфраструктуре Active Directory
.DESCRIPTION
    Модуль предоставляет функции для управления компьютерами и серверами в доменной инфраструктуре Active Directory:
    Вызовы публичных функций журналируются вместе с параметрами и результатом выполнения.

    Remove-AppOnRemotePC - удаляет приложение на удаленном компьютере
    Find-KBOnRemotePC - ищет установленный KB на удаленном компьютере
    Get-InstalledWindowsUpdate - получает названия пакетов обновлений, подходящих под заданные фильтры
    Install-WindowsUpdateOnRemotePC - копирует MSU на удаленный компьютер, распаковывает его и устанавливает CAB через DISM,
        возвращая структурированный результат установки (Status, ExitCode, NeedsReboot, Verified)
    Install-MsiOnRemotePC - устанавливает MSI пакет на удаленном компьютере
    Install-ExeOnRemotePC - копирует и устанавливает EXE-пакет на удаленном компьютере
    Start-WsusAgent - инициирует поиск обновлений через клиент Windows Update на удаленном компьютере
    Get-WinBuild - получает версию сборки Windows на удаленном компьютере
    Copy-ToRemotePC - копирует файл на удаленный компьютер
    Copy-ToRemotePCWithSession - копирует файл на удаленный компьютер через сессию PowerShell Remoting
    Get-LocalAdmin - получает список локальных администраторов на удаленном компьютере
    Get-LocalFile - получает сведения о версии указанного файла на удаленном компьютере
    Get-EventLogRemotePC - получает события из журнала событий на удаленном компьютере
    Start-RemoteProgram - запускает программу на удаленном компьютере
    Get-AppFromRemotePC - получает название и версию указанного приложения на удаленном компьютере
    Disable-ServiceOnRemotePC - отключает службу на удаленном компьютере
    Start-ServiceOnRemotePC - запускает службу на удаленном компьютере
    Enable-ServiceOnRemotePC - включает службу на удаленном компьютере
    Set-ServiceStartupTypeOnRemotePC - изменяет тип запуска службы на удаленном компьютере
    Get-ServiceStartupTypeOnRemotePC - получает тип запуска службы на удаленном компьютере
    Get-ServiceStatusOnRemotePC - получает статус службы на удаленном компьютере
    Fix-Winrm - исправляет ошибки в работе WinRM на удаленном компьютере
    Disable-WindowsFirewallOnRemotePC - отключает брандмауэр Windows на удаленном компьютере
    Enable-WindowsFirewallOnRemotePC - включает брандмауэр Windows на удаленном компьютере
    Enable-RemoteRegistryOnRemotePC - включает службу удаленного реестра на удаленном компьютере
    Disable-RemoteRegistryOnRemotePC - отключает службу удаленного реестра на удаленном компьютере

.NOTES
    Совместимость: Windows PowerShell 5.1, PowerShell 7+.
    Автор: Aleksandr Savgirya
    Дата: 2026-10-08

.FUNCTIONS
    Copy-ToRemotePC, Copy-ToRemotePCWithSession, Get-LocalAdmin, Get-LocalFile, Start-RemoteProgram, Get-WinBuild, Get-InstalledWindowsUpdate,
    Install-WindowsUpdateOnRemotePC, Install-MsiOnRemotePC, Install-ExeOnRemotePC,
    Find-KBOnRemotePC, Remove-AppOnRemotePC, Get-AppFromRemotePC, Start-WsusAgent, Disable-ServiceOnRemotePC,
    Start-ServiceOnRemotePC, Enable-ServiceOnRemotePC, Set-ServiceStartupTypeOnRemotePC,
    Get-ServiceStartupTypeOnRemotePC, Get-ServiceStatusOnRemotePC, Get-EventLogRemotePC
#>

. (Join-Path $PSScriptRoot 'RemoteMgmt.ScriptHelpers.ps1')

function Copy-ToRemotePC {
    param (
        [string]$ComputerName,
        [string]$SourcePath,
        [string]$RemotePath
    )
    try {
        $dest = "\\"+$ComputerName+"\"+$RemotePath
        Copy-Item -Path $SourcePath -Destination $dest
    }
    catch {
        Write-Warning "Ошибка при обработке АРМ  $ComputerName :  $_ "
        return $false
    }
}

function Copy-ToRemotePCWithSession {
    param (
        [Parameter(Mandatory)]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [string]$SourcePath,

        [Parameter(Mandatory)]
        [string]$RemotePath
    )

    try {
        $session = New-PSSession -ComputerName $ComputerName -ErrorAction Stop
        Copy-Item -Path $SourcePath -Destination $RemotePath -ToSession $session -Force -ErrorAction Stop
        Remove-PSSession -Session $session -ErrorAction SilentlyContinue
        return $true
    }
    catch {
        Write-Warning "Ошибка при обработке АРМ  $ComputerName :  $_ "
        if ($session) {
            Remove-PSSession -Session $session -ErrorAction SilentlyContinue
        }
        return $false
    }
}

function Get-LocalAdmin{
    param(
        [string] $ComputerName
    )
    try{
        # Проверяем доступность компьютера
        if (Test-Connection -ComputerName $ComputerName -Count 1 -Quiet)
        {
            # Выполнение действия на удаленном АРМ
            $response = Invoke-Command -ComputerName $ComputerName -ScriptBlock{
                Get-LocalGroupMember -Group 'Administrators'
            } -ErrorAction Stop
            return $response
        }
        else
        {
            Write-Warning "Компьютер $ComputerName недоступен"
            return $false
        }

    }
    catch{
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}
function Get-EventLogRemotePC {
    param(
        [string] $ComputerName,
        [string] $Logname = "Application",
        [ValidateRange(1, 1000)]
        [int]$MaxEvents = 24
    )
    try{
        $response = Get-WinEvent -ComputerName $ComputerName `
            -FilterHashtable @{LogName=$Logname} `
            -MaxEvents $MaxEvents `
            -ErrorAction Stop |
            Select-Object Message, Id, TimeCreated
        return $response
    }
    catch{
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}

function Get-LocalFile{
    param(
        [string] $ComputerName,
        [string] $file
    )
    try{
        $fileinfo = Invoke-Command -ComputerName $ComputerName -ScriptBlock{
            (Get-Item $using:file ).VersionInfo
        }
        return $fileinfo
    }
    catch{
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}

function Start-RemoteProgram
{
    param(
        [string] $ComputerName,
        [string] $AppPath,
        [string] $ArgumentList
    )
    try {
        Write-Information "Выполняется запуск программы $AppPath с параметрами`n$ArgumentList`nПК - $ComputerName"
        $response = Invoke-Command -ComputerName $ComputerName -ScriptBlock{
            Start-Process -FilePath $using:AppPath -ArgumentList $using:ArgumentList
        }
        return $response
    }
    catch {
        Write-Warning "Ошибка при запуске приложения $AppPath с параметрами\n$ArgumentList"
        return $false
    }
}

function Get-WinBuild
{
    param(
        [string] $ComputerName
    )
    try {
        $response = Invoke-Command -ComputerName $ComputerName -ScriptBlock{
            Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" | Select-Object ProductName,DisplayVersion,ReleaseId,UBR
        }
        return $response
    }
    catch {
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}

function Get-InstalledWindowsUpdate
{
    param(
        [string] $ComputerName
    )
    try {
        $updates = Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            Get-Package |
                Where-Object {
                    $_.Name -like "*Cumulative Update*" -or
                    $_.Name -like "*накопительное обновление*" -or
                    $_.Name -like "*NET*"
                } |
                Select-Object Name
        }
        return $updates
    }
    catch {
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}

function New-UpdateInstallResult {
    param (
        [Parameter(Mandatory)]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [string]$UpdatePath,

        [Parameter(Mandatory)]
        [ValidateSet('Installed', 'RebootRequired', 'AlreadyInstalled', 'NotApplicable', 'Cancelled', 'AccessDenied', 'Timeout', 'Failed')]
        [string]$Status,

        [long]$ExitCode = 0,

        [string]$Message = '',

        [Nullable[bool]]$Verified = $null,

        [TimeSpan]$Duration = [TimeSpan]::Zero
    )

    [pscustomobject][ordered]@{
        ComputerName = $ComputerName
        UpdatePath   = $UpdatePath
        Status       = $Status
        Success      = $Status -in @('Installed', 'RebootRequired', 'AlreadyInstalled')
        ExitCode     = $ExitCode
        NeedsReboot  = $Status -eq 'RebootRequired'
        Verified     = $Verified
        Duration     = $Duration
        Message      = $Message
    }
}

function New-UpdateInstallFailure {
    param (
        [Parameter(Mandatory)]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [string]$UpdatePath,

        [Parameter(Mandatory)]
        [datetime]$Started,

        [Parameter(Mandatory)]
        [string]$Message
    )

    New-UpdateInstallResult -ComputerName $ComputerName -UpdatePath $UpdatePath `
        -Status 'Failed' -Message $Message -Duration ((Get-Date) - $Started)
}

function ConvertTo-WindowsUpdateUnsignedCode {
    param (
        [Parameter(Mandatory)]
        [long]$ExitCode
    )

    # Process.ExitCode may return an HRESULT as a negative Int32.
    if ($ExitCode -lt 0) {
        return ($ExitCode + 4294967296)
    }

    return $ExitCode
}

function Get-WindowsUpdateInstallStatus {
    param (
        [Parameter(Mandatory)]
        [long]$ExitCode
    )

    $code = ConvertTo-WindowsUpdateUnsignedCode -ExitCode $ExitCode

    switch ($code) {
        0 { return 'Installed' }              # ERROR_SUCCESS
        3010 { return 'RebootRequired' }      # ERROR_SUCCESS_REBOOT_REQUIRED
        2359302 { return 'AlreadyInstalled' } # 0x00240006 WU_S_ALREADY_INSTALLED
        2149842967 { return 'NotApplicable' } # 0x80240017 WU_E_NOT_APPLICABLE
        2149842955 { return 'Cancelled' }     # 0x8024000B WU_E_CALL_CANCELLED
        2147942405 { return 'AccessDenied' }  # 0x80070005 E_ACCESSDENIED
        5 { return 'AccessDenied' }           # ERROR_ACCESS_DENIED
        default { return 'Failed' }
    }
}

function Get-WindowsUpdateInstallMessage {
    param (
        [Parameter(Mandatory)]
        [string]$Status,

        [Parameter(Mandatory)]
        [long]$ExitCode,

        [string]$Installer = 'dism.exe'
    )

    $hexCode = '0x{0:X8}' -f (ConvertTo-WindowsUpdateUnsignedCode -ExitCode $ExitCode)

    switch ($Status) {
        'Installed' { return 'Обновление установлено.' }
        'RebootRequired' { return 'Обновление установлено, требуется перезагрузка компьютера.' }
        'AlreadyInstalled' { return 'Обновление уже установлено ранее, повторная установка не требуется.' }
        'NotApplicable' { return "Обновление не применимо к целевой ОС, архитектуре или версии ($hexCode)." }
        'Cancelled' { return "Установка отменена ($hexCode)." }
        'AccessDenied' { return "Отказано в доступе ($hexCode): $Installer запущен от имени учетной записи WinRM. Проверьте ее членство в локальной группе Administrators и ограничения WinRM/JEA." }
        default { return "$Installer завершился с кодом $ExitCode ($hexCode)." }
    }
}

function Open-RemoteSession {
    param (
        [Parameter(Mandatory)]
        [string]$ComputerName
    )

    New-PSSession -ComputerName $ComputerName -ErrorAction Stop
}

function Close-RemoteSession {
    param ($Session)

    if ($Session) {
        Remove-PSSession -Session $Session -ErrorAction SilentlyContinue
    }
}

function Get-RemoteTempPath {
    param (
        [Parameter(Mandatory)]
        $Session,

        [Parameter(Mandatory)]
        [string]$FileName
    )

    # Каталог Temp вычисляется на целевом компьютере: он может быть не на C:.
    [string](Invoke-Command -Session $Session -ScriptBlock {
            param ($Name)

            Join-Path -Path (Join-Path -Path $env:SystemRoot -ChildPath 'Temp') -ChildPath $Name
        } -ArgumentList $FileName -ErrorAction Stop)
}

function Copy-UpdateFileToRemotePC {
    param (
        [Parameter(Mandatory)]
        $Session,

        [Parameter(Mandatory)]
        [string]$SourcePath,

        [Parameter(Mandatory)]
        [string]$DestinationPath
    )

    # Передача по WinRM вместо административной шары C$: не нужен SMB.
    Copy-Item -LiteralPath $SourcePath -Destination $DestinationPath -ToSession $Session -Force -ErrorAction Stop
}

function Remove-RemoteTempFile {
    param (
        [Parameter(Mandatory)]
        $Session,

        [Parameter(Mandatory)]
        [string]$RemotePath
    )

    Invoke-Command -Session $Session -ScriptBlock {
        param ($Path)

        Remove-Item -LiteralPath $Path -Force -Recurse -ErrorAction SilentlyContinue
    } -ArgumentList $RemotePath -ErrorAction SilentlyContinue | Out-Null
}

function Invoke-RemoteExeInstaller {
    param (
        [Parameter(Mandatory)]
        $Session,

        [Parameter(Mandatory)]
        [string]$RemotePath,

        [string]$ExeArgs = '',

        [ValidateRange(1, 86400)]
        [int]$TimeoutSeconds = 1800
    )

    Invoke-Command -Session $Session -ArgumentList $RemotePath, $ExeArgs, $TimeoutSeconds -ScriptBlock {
        param ($PathToExe, $Arguments, $Timeout)

        if (-not (Test-Path -LiteralPath $PathToExe -PathType Leaf)) {
            throw "EXE-установщик не найден на компьютере: $PathToExe"
        }

        $startProcessParameters = @{
            FilePath    = $PathToExe
            PassThru    = $true
            ErrorAction = 'Stop'
        }
        if (-not [string]::IsNullOrWhiteSpace($Arguments)) {
            $startProcessParameters.ArgumentList = $Arguments
        }

        $process = Start-Process @startProcessParameters
        if (-not $process.WaitForExit($Timeout * 1000)) {
            try { $process.Kill() }
            catch { Write-Verbose "Не удалось остановить установщик: $($_.Exception.Message)" }
            throw "Установка EXE превысила таймаут $Timeout секунд"
        }

        [pscustomobject]@{
            ExitCode = $process.ExitCode
        }
    } -ErrorAction Stop
}

function Remove-RemoteExeInstaller {
    param (
        [Parameter(Mandatory)]
        $Session,

        [Parameter(Mandatory)]
        [string]$RemotePath
    )

    Invoke-Command -Session $Session -ArgumentList $RemotePath -ScriptBlock {
        param ($PathToExe)
        if (Test-Path -LiteralPath $PathToExe -PathType Leaf) {
            Remove-Item -LiteralPath $PathToExe -Force -ErrorAction Stop
        }
    } -ErrorAction Stop
}

function Invoke-RemoteCabInstall {
    param (
        [Parameter(Mandatory)]
        $Session,

        [Parameter(Mandatory)]
        [string]$RemotePath,

        [ValidateRange(1, 86400)]
        [int]$TimeoutSeconds = 1800
    )

    Invoke-Command -Session $Session -ScriptBlock {
        param ($LocalPackagePath, $TimeoutMs)

        $dismPath = Join-Path $env:SystemRoot 'System32\dism.exe'
        $arguments = @('/Online', '/Add-Package', "/PackagePath:`"$LocalPackagePath`"", '/Quiet', '/NoRestart')

        $process = Start-Process -FilePath $dismPath -ArgumentList $arguments -PassThru -ErrorAction Stop
        if (-not $process.WaitForExit($TimeoutMs)) {
            try { $process.Kill() }
            catch { Write-Verbose "Не удалось остановить dism.exe: $($_.Exception.Message)" }
            return [pscustomobject]@{ ExitCode = -1; TimedOut = $true; Installer = 'dism.exe' }
        }

        return [pscustomobject]@{ ExitCode = [int]$process.ExitCode; TimedOut = $false; Installer = 'dism.exe' }
    } -ArgumentList $RemotePath, ($TimeoutSeconds * 1000) -ErrorAction Stop
}

function Invoke-RemoteMsuExtract {
    param (
        [Parameter(Mandatory)]
        $Session,

        [Parameter(Mandatory)]
        [string]$RemotePath,

        [Parameter(Mandatory)]
        [string]$DestinationPath,

        [ValidateRange(1, 86400)]
        [int]$TimeoutSeconds = 1800
    )

    Invoke-Command -Session $Session -ScriptBlock {
        param ($LocalUpdatePath, $DestPath, $TimeoutMs)

        New-Item -Path $DestPath -ItemType Directory -Force -ErrorAction Stop | Out-Null
        $expandPath = Join-Path $env:SystemRoot 'System32\expand.exe'
        $arguments = @('-f:*', "`"$LocalUpdatePath`"", "`"$DestPath`"")

        $process = Start-Process -FilePath $expandPath -ArgumentList $arguments -PassThru -ErrorAction Stop
        if (-not $process.WaitForExit($TimeoutMs)) {
            try { $process.Kill() }
            catch { Write-Verbose "Не удалось остановить expand.exe: $($_.Exception.Message)" }
            return [pscustomobject]@{ ExitCode = -1; TimedOut = $true; Installer = 'expand.exe (распаковка MSU)' }
        }

        return [pscustomobject]@{
            ExitCode = [int]$process.ExitCode
            TimedOut = $false
            Installer = 'expand.exe (распаковка MSU)'
        }
    } -ArgumentList $RemotePath, $DestinationPath, ($TimeoutSeconds * 1000) -ErrorAction Stop
}

function Invoke-RemoteMsuExtractAndCabInstall {
    param (
        [Parameter(Mandatory)]
        $Session,

        [Parameter(Mandatory)]
        [string]$RemotePath,

        [Parameter(Mandatory)]
        [int]$TimeoutSeconds
    )

    $cabTempPath = Get-RemoteTempPath -Session $Session -FileName (
        '{0}_extract' -f [System.IO.Path]::GetFileNameWithoutExtension($RemotePath)
    )

    try {
        $extractResult = Invoke-RemoteMsuExtract -Session $Session -RemotePath $RemotePath `
            -DestinationPath $cabTempPath -TimeoutSeconds $TimeoutSeconds
        if ($extractResult.TimedOut -or
            (ConvertTo-WindowsUpdateUnsignedCode -ExitCode $extractResult.ExitCode) -ne 0) {
            return $extractResult
        }

        $cabFiles = @(
            Invoke-Command -Session $Session -ScriptBlock {
                param ($DestPath)
                Get-ChildItem -LiteralPath $DestPath -File -Filter '*.cab' |
                    Where-Object { $_.Name -notmatch '(?i)^WSUSSCAN\.cab$' } |
                    Sort-Object @{ Expression = { if ($_.Name -match '(?i)SSU|ServicingStack') { 0 } else { 1 } } }, Name |
                    Select-Object -ExpandProperty FullName
            } -ArgumentList $cabTempPath -ErrorAction Stop
        )

        if ($cabFiles.Count -eq 0) {
            throw "В распакованном MSU не найдено установочных CAB-файлов: $cabTempPath."
        }

        $rebootRequired = $false
        foreach ($cabFile in $cabFiles) {
            Write-Verbose "Установка CAB через DISM: $cabFile"
            $cabResult = Invoke-RemoteCabInstall -Session $Session -RemotePath $cabFile `
                -TimeoutSeconds $TimeoutSeconds
            if ($cabResult.TimedOut) {
                return $cabResult
            }

            $cabExitCode = ConvertTo-WindowsUpdateUnsignedCode -ExitCode $cabResult.ExitCode
            if ($cabExitCode -eq 3010) {
                $rebootRequired = $true
            }
            elseif ($cabExitCode -ne 0) {
                return $cabResult
            }
        }

        return [pscustomobject]@{
            ExitCode       = if ($rebootRequired) { 3010 } else { 0 }
            TimedOut       = $false
            Installer      = 'dism.exe'
            UsedCabFallback = $true
        }
    }
    finally {
        Remove-RemoteTempFile -Session $Session -RemotePath $cabTempPath
    }
}

function Test-RemoteHotfixInstalled {
    param (
        [Parameter(Mandatory)]
        $Session,

        [Parameter(Mandatory)]
        [string]$Kb
    )

    [bool](Invoke-Command -Session $Session -ScriptBlock {
            param ($HotfixId)

            $null -ne (Get-HotFix -Id $HotfixId -ErrorAction SilentlyContinue)
        } -ArgumentList $Kb -ErrorAction Stop)
}

function Install-WindowsUpdateFileOnRemotePC {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [string]$UpdatePath,

        [ValidateRange(1, 86400)]
        [int]$TimeoutSeconds = 1800,

        [switch]$SkipVerification
    )

    $started = Get-Date

    if ([System.IO.Path]::GetExtension($UpdatePath) -ne '.msu') {
        return New-UpdateInstallFailure -ComputerName $ComputerName -UpdatePath $UpdatePath -Started $started `
            -Message "Ожидается автономный файл обновления с расширением .msu: $UpdatePath (для .cab используйте DISM)."
    }
    if (-not (Test-Path -LiteralPath $UpdatePath -PathType Leaf)) {
        return New-UpdateInstallFailure -ComputerName $ComputerName -UpdatePath $UpdatePath -Started $started `
            -Message "Файл обновления не найден или недоступен: $UpdatePath"
    }
    # Имя файла без пути: split по обоим разделителям, чтобы не зависеть от платформы.
    $leafName = ($UpdatePath -split '[\\/]')[-1]
    $updateFileName = '{0}_{1}.msu' -f [guid]::NewGuid().ToString('N'), [System.IO.Path]::GetFileNameWithoutExtension($leafName)
    $session = $null
    $remotePath = $null
    $result = $null
    $installStarted = $false

    Write-Verbose "Копирование $UpdatePath на $ComputerName через сессию PowerShell Remoting."

    try {
        $session = Open-RemoteSession -ComputerName $ComputerName
        $remotePath = Get-RemoteTempPath -Session $session -FileName $updateFileName
        Copy-UpdateFileToRemotePC -Session $session -SourcePath $UpdatePath -DestinationPath $remotePath

        $installStarted = $true
        $install = Invoke-RemoteMsuExtractAndCabInstall -Session $session -RemotePath $remotePath `
            -TimeoutSeconds $TimeoutSeconds

        $installerName = if ($install.PSObject.Properties['Installer'] -and $install.Installer) {
            $install.Installer
        }
        else {
            'dism.exe'
        }

        if ($install.TimedOut) {
            $result = New-UpdateInstallResult -ComputerName $ComputerName -UpdatePath $UpdatePath `
                -Status 'Timeout' -ExitCode -1 -Duration ((Get-Date) - $started) `
                -Message ("Превышен таймаут {0} с: {1} остановлен. Проверьте состояние установки на компьютере вручную." -f $TimeoutSeconds, $installerName)
        }
        else {
            $exitCode = [long]$install.ExitCode
            $status = Get-WindowsUpdateInstallStatus -ExitCode $exitCode
            $result = New-UpdateInstallResult -ComputerName $ComputerName -UpdatePath $UpdatePath `
                -Status $status -ExitCode $exitCode -Duration ((Get-Date) - $started) `
                -Message (Get-WindowsUpdateInstallMessage -Status $status -ExitCode $exitCode -Installer $installerName)

            $kb = Get-UpdateKbNumber -Path $UpdatePath
            if (-not $SkipVerification -and $kb -and $status -in @('Installed', 'RebootRequired')) {
                $verified = $null
                try {
                    $verified = Test-RemoteHotfixInstalled -Session $session -Kb $kb
                }
                catch {
                    Write-Verbose "Не удалось проверить установку $kb на $ComputerName : $($_.Exception.Message)"
                }

                $result.Verified = $verified
                if ($verified -eq $false) {
                    $result.Message = "$($result.Message) $kb не найден в Get-HotFix: возможен pending reboot или обновление не отражается в Win32_QuickFixEngineering."
                }
            }
        }
    }
    catch {
        $exceptionCode = ConvertTo-WindowsUpdateUnsignedCode -ExitCode $_.Exception.HResult
        $accessDenied = $exceptionCode -eq 2147942405 -or
            $_.Exception.Message -match '(?i)\b2147942405\b|0x80070005|0x00000005'

        if ($installStarted -and $accessDenied) {
            $reportedCode = if ($_.Exception.Message -match '\b2147942405\b') { 2147942405 } else { $_.Exception.HResult }
            $result = New-UpdateInstallResult -ComputerName $ComputerName -UpdatePath $UpdatePath `
                -Status 'AccessDenied' -ExitCode $reportedCode -Duration ((Get-Date) - $started) `
                -Message (Get-WindowsUpdateInstallMessage -Status 'AccessDenied' -ExitCode $reportedCode -Installer 'expand.exe/DISM')
        }
        else {
            $result = New-UpdateInstallFailure -ComputerName $ComputerName -UpdatePath $UpdatePath -Started $started `
                -Message $_.Exception.Message
        }
    }
    finally {
        if ($session) {
            if ($remotePath) {
                try {
                    Remove-RemoteTempFile -Session $session -RemotePath $remotePath
                }
                catch {
                    Write-Verbose "Не удалось удалить временный файл на $ComputerName : $($_.Exception.Message)"
                }
            }
            try {
                Close-RemoteSession -Session $session
            }
            catch {
                Write-Verbose "Не удалось закрыть сессию с $ComputerName : $($_.Exception.Message)"
            }
        }
    }

    if (-not $result.Success) {
        Write-Warning "Ошибка при установке обновления на компьютере $ComputerName из файла $UpdatePath : $($result.Message)"
    }

    return $result
}

function Install-WindowsUpdateOnRemotePC {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [string]$UpdatePath,

        [ValidateRange(1, 86400)]
        [int]$TimeoutSeconds = 1800,

        [switch]$SkipVerification
    )

    Install-WindowsUpdateFileOnRemotePC -ComputerName $ComputerName -UpdatePath $UpdatePath `
        -TimeoutSeconds $TimeoutSeconds -SkipVerification:$SkipVerification
}

function Start-WsusAgent {
    param (
        [string]$ComputerName
    )
    try {
        Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            Start-Service -Name 'wuauserv' -ErrorAction Stop

            $usoClientPath = Join-Path $env:SystemRoot 'System32\UsoClient.exe'
            if (Test-Path -LiteralPath $usoClientPath) {
                Start-Process -FilePath $usoClientPath -ArgumentList 'StartScan' -ErrorAction Stop
            }
            else {
                Start-Process -FilePath 'wuauclt.exe' -ArgumentList '/detectnow' -ErrorAction Stop
                Start-Process -FilePath 'wuauclt.exe' -ArgumentList '/reportnow' -ErrorAction Stop
            }
        } -ErrorAction Stop
        return $true
    }
    catch {
        Write-Warning "Ошибка при запуске поиска обновлений WSUS на компьютере $ComputerName : $_"
        return $false
    }
}

function Install-MsiOnRemotePC {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [string]$MsiPath,

        [string]$MsiArgs = '',

        [ValidateRange(1, 86400)]
        [int]$TimeoutSeconds = 1800
    )

    try {
        if (-not (Test-Connection -ComputerName $ComputerName -Count 1 -Quiet)) {
            Write-Warning "Компьютер $ComputerName недоступен"
            return $false
        }

        Invoke-Command -ComputerName $ComputerName -ArgumentList $MsiPath, $MsiArgs, $TimeoutSeconds -ScriptBlock {
            param ($PathToMsi, $Arguments, $Timeout)

            if (-not (Test-Path -LiteralPath $PathToMsi -PathType Leaf)) {
                throw "MSI-пакет не найден на компьютере: $PathToMsi"
            }

            $msiexecArguments = @('/i', "`"$PathToMsi`"")
            if (-not [string]::IsNullOrWhiteSpace($Arguments)) {
                $msiexecArguments += $Arguments
            }

            $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList $msiexecArguments -PassThru -ErrorAction Stop
            if (-not $process.WaitForExit($Timeout * 1000)) {
                try { $process.Kill() }
                catch { Write-Verbose "Не удалось остановить msiexec.exe: $($_.Exception.Message)" }
                throw "Установка MSI превысила таймаут $Timeout секунд"
            }

            # 3010 и 1641 - установка успешна, нужна перезагрузка
            if ($process.ExitCode -in @(3010, 1641)) {
                Write-Warning 'MSI установлен; для завершения установки требуется перезагрузка компьютера.'
            }
            elseif ($process.ExitCode -ne 0) {
                throw "msiexec.exe завершился с кодом $($process.ExitCode)"
            }
        } -ErrorAction Stop

        return $true
    }
    catch {
        Write-Warning "Ошибка при установке MSI на компьютере $ComputerName из файла $MsiPath : $($_.Exception.Message)"
        return $false
    }
}

function Install-ExeOnRemotePC {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ExePath,

        [string]$ExeArgs = '',

        [ValidateRange(1, 86400)]
        [int]$TimeoutSeconds = 1800
    )

    $session = $null
    $remoteExePath = $null
    $processResult = $null
    $operationError = $null
    $cleanupError = $null
    $localExePath = $null

    try {
        $localExePath = (Resolve-Path -LiteralPath $ExePath -ErrorAction Stop).Path
        if (-not (Test-Path -LiteralPath $localExePath -PathType Leaf) -or
            [System.IO.Path]::GetExtension($localExePath) -ine '.exe') {
            throw "Укажите существующий EXE-файл установщика: $ExePath"
        }

        $session = Open-RemoteSession -ComputerName $ComputerName
        $remoteExeName = '{0}-{1}.exe' -f `
            [System.IO.Path]::GetFileNameWithoutExtension($localExePath), [Guid]::NewGuid().ToString('N')
        $remoteExePath = Get-RemoteTempPath -Session $session -FileName $remoteExeName
        Copy-UpdateFileToRemotePC -Session $session -SourcePath $localExePath -DestinationPath $remoteExePath
        $processResult = Invoke-RemoteExeInstaller -Session $session -RemotePath $remoteExePath `
            -ExeArgs $ExeArgs -TimeoutSeconds $TimeoutSeconds
    }
    catch {
        $operationError = $_.Exception.Message
    }
    finally {
        if ($null -ne $session) {
            if (-not [string]::IsNullOrWhiteSpace($remoteExePath)) {
                try {
                    Remove-RemoteExeInstaller -Session $session -RemotePath $remoteExePath
                }
                catch {
                    $cleanupError = $_.Exception.Message
                }
            }

            Close-RemoteSession -Session $session
        }
    }

    $exitCode = if ($null -ne $processResult) { $processResult.ExitCode } else { $null }
    $isSuccess = $null -ne $exitCode -and $exitCode -in @(0, 3010, 1641) -and
        [string]::IsNullOrWhiteSpace($operationError) -and
        [string]::IsNullOrWhiteSpace($cleanupError)
    $needsReboot = $exitCode -in @(3010, 1641)
    $status = if ($isSuccess -and $needsReboot) { 'RebootRequired' } elseif ($isSuccess) { 'Installed' } else { 'Failed' }
    $message = if (-not [string]::IsNullOrWhiteSpace($operationError)) {
        $operationError
    }
    elseif (-not [string]::IsNullOrWhiteSpace($cleanupError)) {
        "Установщик завершился, но не удалось удалить временный файл $remoteExePath. Ошибка: $cleanupError"
    }
    elseif (-not $isSuccess) {
        "Установщик завершился с кодом $exitCode."
    }
    elseif ($needsReboot) {
        "Программа установлена на $ComputerName; требуется перезагрузка."
    }
    else {
        "Программа успешно установлена на $ComputerName."
    }

    [pscustomobject]@{
        ComputerName = $ComputerName
        ExePath      = $localExePath
        Status       = $status
        Success      = $isSuccess
        ExitCode     = $exitCode
        NeedsReboot  = $needsReboot
        Message      = $message
    }
}

function Find-KBOnRemotePC
{
param(
    [string] $ComputerName,
    [string] $kb
)
    try{
        $kbinfo = Invoke-Command -ComputerName $ComputerName -ScriptBlock{
            Get-HotFix -id $using:kb | Select-Object HotFixID,InstalledOn
        }
        return $kbinfo
    }
    catch{
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}

function Remove-AppOnRemotePC
{
    param (
        [string]$ComputerName,
        [string]$App
    )
    try
    {
        # Проверяем доступность компьютера
        if (Test-Connection -ComputerName $ComputerName -Count 1 -Quiet)
        {
            # Удаляем указанный пакет на удаленном компьютере
            Invoke-Command -ComputerName $ComputerName -ScriptBlock {
                Get-Package -Name $Using:App | Uninstall-Package
            } -ErrorAction Stop
            return $true
        } else
        {
            Write-Warning "Компьютер $ComputerName недоступен"
            return $false
        }
    }
    catch
    {
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}
function Get-AppFromRemotePC
{
param (
        [string]$ComputerName,
        [string]$App
    )
    try
    {
        # Проверяем доступность компьютера
        if (Test-Connection -ComputerName $ComputerName -Count 1 -Quiet)
        {
            # Выполнение действия на удаленном АРМ
            $appInfo = Invoke-Command -ComputerName $ComputerName -ScriptBlock{
                Get-Package -Name $Using:App | Select-Object Name,Version
            } -ErrorAction Stop
            return $appInfo
        }
        else
        {
            Write-Warning "Компьютер $ComputerName недоступен"
            return $false
        }
    } catch
    {
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}

function Get-ServiceStartupTypeOnRemotePC {
    param (
        [string]$ComputerName,
        [string]$ServiceName
    )
    try {
        $startupType = Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            (Get-Service -Name $using:ServiceName).StartupType
        } -ErrorAction Stop
        return $startupType
    }
    catch {
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}

function Get-ServiceStatusOnRemotePC {
    param (
        [string]$ComputerName,
        [string]$ServiceName
    )
    try {
        $status = Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            (Get-Service -Name $using:ServiceName).Status
        } -ErrorAction Stop
        return $status
    }
    catch {
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}

function Disable-ServiceOnRemotePC {
    param (
        [string]$ComputerName,
        [string]$ServiceName
    )
    try {
        Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            Stop-Service -Name $using:ServiceName -Force
            Set-Service -Name $using:ServiceName -StartupType Disabled
        } -ErrorAction Stop
        return $true
    }
    catch {
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}

function Start-ServiceOnRemotePC {
    param (
        [string]$ComputerName,
        [string]$ServiceName
    )
    try {
        Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            Start-Service -Name $using:ServiceName
        } -ErrorAction Stop
        return $true
    }
    catch {
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}

function Enable-ServiceOnRemotePC {
    param (
        [string]$ComputerName,
        [string]$ServiceName,
        [string]$StartupType = "Automatic"  # Значение по умолчанию - Automatic
    )
    try {
        Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            Set-Service -Name $using:ServiceName -StartupType $using:StartupType
            Start-Service -Name $using:ServiceName
        } -ErrorAction Stop
        return $true
    }
    catch {
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}

function Set-ServiceStartupTypeOnRemotePC {
    param (
        [string]$ComputerName,
        [string]$ServiceName,
        [string]$StartupType
    )
    try {
        Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            Set-Service -Name $using:ServiceName -StartupType $using:StartupType
        } -ErrorAction Stop
        return $true
    }
    catch {
        Write-Warning "Ошибка при обработке компьютера $ComputerName : $_"
        return $false
    }
}

$script:RemoteMgmtLogLock = New-Object object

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

function Get-RemoteMgmtCurrentAccount {
    if ([Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) {
        return [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    }

    return [Environment]::UserName
}

function Write-RemoteMgmtLog {
    param (
        [string]$OperationId,
        [string]$FunctionName,
        [string]$ComputerName,
        [string]$Target,
        [System.Collections.IDictionary]$Parameters,
        [ValidateSet('Started', 'Succeeded', 'Failed', 'Skipped')]
        [string]$Status,
        [string]$Message
    )

    try {
        $logPath = Get-RemoteMgmtLogPath
        $logDirectory = [System.IO.Path]::GetDirectoryName($logPath)
        if ([string]::IsNullOrWhiteSpace($logDirectory)) {
            $logDirectory = [Environment]::CurrentDirectory
        }
        [System.IO.Directory]::CreateDirectory($logDirectory) | Out-Null

        $timestamp = [DateTimeOffset]::Now
        $entry = [ordered]@{
            Timestamp    = $timestamp.ToString('o')
            TimestampUtc = $timestamp.UtcDateTime.ToString('o')
            Account      = Get-RemoteMgmtCurrentAccount
            OperationId  = $OperationId
            Function     = $FunctionName
            ComputerName = $ComputerName
            Target       = $Target
            Parameters   = $Parameters
            Status       = $Status
            Message      = $Message
        }
        $line = ($entry | ConvertTo-Json -Compress) + [Environment]::NewLine

        [System.Threading.Monitor]::Enter($script:RemoteMgmtLogLock)
        try {
            [System.IO.File]::AppendAllText(
                $logPath,
                $line,
                ([System.Text.UTF8Encoding]::new($false))
            )
        }
        finally {
            [System.Threading.Monitor]::Exit($script:RemoteMgmtLogLock)
        }
    }
    catch {
        Write-Warning "Не удалось записать журнал remote-mgmt: $_"
    }
}

function Get-RemoteMgmtLog {
    [CmdletBinding()]
    param (
        [string]$LogPath,

        [DateTimeOffset]$From,

        [DateTimeOffset]$To,

        [ValidateSet('Started', 'Succeeded', 'Failed', 'Skipped')]
        [string[]]$Status,

        [string]$FunctionName,

        [string]$ComputerName,

        [string]$Account
    )

    if ($From -and $To -and $From -gt $To) {
        throw 'The -From value must not be later than -To.'
    }

    if ([string]::IsNullOrWhiteSpace($LogPath)) {
        $LogPath = Get-RemoteMgmtLogPath
    }
    else {
        $LogPath = [System.IO.Path]::GetFullPath($LogPath)
    }

    if (-not [System.IO.File]::Exists($LogPath)) {
        throw "RemoteMgmt log file was not found: $LogPath"
    }

    $reader = [System.IO.StreamReader]::new($LogPath)
    $lineNumber = 0
    try {
        while ($null -ne ($line = $reader.ReadLine())) {
            $lineNumber++
            if ([string]::IsNullOrWhiteSpace($line)) {
                continue
            }

            try {
                $entry = ConvertFrom-Json -InputObject $line -ErrorAction Stop
            }
            catch {
                throw "Invalid JSON in RemoteMgmt log '$LogPath' at line $lineNumber`: $($_.Exception.Message)"
            }

            $timestampText = if ($entry.PSObject.Properties['Timestamp'] -and $entry.Timestamp) {
                $entry.Timestamp
            }
            elseif ($entry.PSObject.Properties['TimestampUtc']) {
                $entry.TimestampUtc
            }
            else {
                $null
            }
            if ([string]::IsNullOrWhiteSpace([string]$timestampText)) {
                throw "RemoteMgmt log entry at line $lineNumber has no Timestamp or TimestampUtc."
            }

            try {
                if ($timestampText -is [DateTime]) {
                    $timestamp = [DateTimeOffset]$timestampText
                }
                elseif ($timestampText -is [DateTimeOffset]) {
                    $timestamp = $timestampText
                }
                else {
                    $timestamp = [DateTimeOffset]::Parse(
                        [string]$timestampText,
                        [System.Globalization.CultureInfo]::InvariantCulture,
                        [System.Globalization.DateTimeStyles]::RoundtripKind
                    )
                }
            }
            catch {
                throw "Invalid timestamp in RemoteMgmt log '$LogPath' at line $lineNumber`: $($_.Exception.Message)"
            }

            $entry | Add-Member -NotePropertyName Timestamp -NotePropertyValue $timestamp.ToLocalTime().ToString('o') -Force
            if ($From -and $timestamp -lt $From) {
                continue
            }
            if ($To -and $timestamp -gt $To) {
                continue
            }
            $entryStatus = if ($entry.PSObject.Properties['Status']) { [string]$entry.Status } else { '' }
            $entryFunction = if ($entry.PSObject.Properties['Function']) { [string]$entry.Function } else { '' }
            $entryComputer = if ($entry.PSObject.Properties['ComputerName']) { [string]$entry.ComputerName } else { '' }
            $entryAccount = if ($entry.PSObject.Properties['Account']) { [string]$entry.Account } else { '' }
            if ($Status -and $Status -notcontains $entryStatus) {
                continue
            }
            if ($FunctionName -and $entryFunction.IndexOf($FunctionName, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
                continue
            }
            if ($ComputerName -and $entryComputer.IndexOf($ComputerName, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
                continue
            }
            if ($Account -and $entryAccount.IndexOf($Account, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
                continue
            }

            $entry
        }
    }
    finally {
        $reader.Dispose()
    }
}

function Repair-Winrm {
    param (
        [string]$ComputerName
    )
    try {
        Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            winrm quickconfig -q
            winrm set winrm/config/service/auth @{Basic="true"}
            winrm set winrm/config/service @{AllowUnencrypted="true"}
            netsh advfirewall firewall add rule name="WinRM" dir=in action=allow protocol=TCP localport=5985
        } -ErrorAction Stop
        return $true
    }
    catch {
        Write-Warning "Ошибка при исправлении WinRM на компьютере $ComputerName : $_"
        return $false
    }
}
function Disable-WindowsFirewallOnRemotePC {
    param (
        [string]$ComputerName
    )
    try {
        Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled False
        } -ErrorAction Stop
        return $true
    }
    catch {
        Write-Warning "Ошибка при отключении брандмауэра Windows на компьютере $ComputerName : $_"
        return $false
    }
}
function Enable-WindowsFirewallOnRemotePC {
    param (
        [string]$ComputerName
    )
    try {
        Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled True
        } -ErrorAction Stop
        return $true
    }
    catch {
        Write-Warning "Ошибка при включении брандмауэра Windows на компьютере $ComputerName : $_"
        return $false
    }
}
function Enable-RemoteRegistryOnRemotePC {
    param (
        [string]$ComputerName
    )
    try {
        Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            Set-Service -Name RemoteRegistry -StartupType Manual
            Start-Service -Name RemoteRegistry
        } -ErrorAction Stop
        return $true
    }
    catch {
        Write-Warning "Ошибка при включении службы удаленного реестра на компьютере $ComputerName : $_"
        return $false
    }
}
function Disable-RemoteRegistryOnRemotePC {
    param (
        [string]$ComputerName
    )
    try {
        Invoke-Command -ComputerName $ComputerName -ScriptBlock {
            Stop-Service -Name RemoteRegistry
            Set-Service -Name RemoteRegistry -StartupType Disabled
        } -ErrorAction Stop
        return $true
    }
    catch {
        Write-Warning "Ошибка при отключении службы удаленного реестра на компьютере $ComputerName : $_"
        return $false
    }
}

$publicFunctions = @(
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
    'Enable-RemoteRegistryOnRemotePC'
    'Disable-RemoteRegistryOnRemotePC'
    'Enable-WindowsFirewallOnRemotePC'
    'Disable-WindowsFirewallOnRemotePC'
)

$script:RemoteMgmtImplementations = @{}
$moduleAst = [System.Management.Automation.Language.Parser]::ParseFile(
    $MyInvocation.MyCommand.Path,
    [ref]$null,
    [ref]$null
)
foreach ($functionName in $publicFunctions) {
    $implementation = (Get-Command -Name $functionName -CommandType Function -ErrorAction Stop).ScriptBlock
    $script:RemoteMgmtImplementations[$functionName] = $implementation
    $sourceFunction = $moduleAst.Find(
        { param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $functionName },
        $true
    )
    $parameterBlock = $sourceFunction.Body.ParamBlock.Extent.Text
    $wrapperDefinition = @"
function $functionName {
    $parameterBlock
    `$operationId = [guid]::NewGuid().ToString()
    `$target = if (`$ComputerName) { `$ComputerName } elseif (`$Username) { `$Username } else { '' }
    `$loggedParameters = [ordered]@{}
    foreach (`$parameterName in `$PSBoundParameters.Keys) {
        if (`$parameterName -match '(?i)password|secret|credential|token|argument|args') {
            `$loggedParameters[`$parameterName] = '[REDACTED]'
        }
        else {
            `$loggedParameters[`$parameterName] = `$PSBoundParameters[`$parameterName]
        }
    }
    Write-RemoteMgmtLog -OperationId `$operationId -FunctionName '$functionName' -ComputerName `$ComputerName -Target `$target -Parameters `$loggedParameters -Status 'Started' -Message 'Operation started.'

    try {
        `$result = & (`$script:RemoteMgmtImplementations['$functionName']) @PSBoundParameters
        `$failed = (`$result -is [bool] -and -not `$result) -or
            (`$null -ne `$result -and `$result.PSObject.Properties['Success'] -and -not `$result.Success)
        if (`$failed) {
            `$failureMessage = 'Operation returned false; check the warning output for details.'
            if (`$result -isnot [bool]) {
                `$failureMessage = 'Operation failed: ' + `$result.Status + '. ' + `$result.Message
            }
            Write-RemoteMgmtLog -OperationId `$operationId -FunctionName '$functionName' -ComputerName `$ComputerName -Target `$target -Parameters `$loggedParameters -Status 'Failed' -Message `$failureMessage
        }
        else {
            Write-RemoteMgmtLog -OperationId `$operationId -FunctionName '$functionName' -ComputerName `$ComputerName -Target `$target -Parameters `$loggedParameters -Status 'Succeeded' -Message 'Operation completed.'
        }
        return `$result
    }
    catch {
        Write-RemoteMgmtLog -OperationId `$operationId -FunctionName '$functionName' -ComputerName `$ComputerName -Target `$target -Parameters `$loggedParameters -Status 'Failed' -Message `$_.Exception.Message
        throw
    }
}
"@
    Invoke-Expression $wrapperDefinition
}

$moduleExports = $publicFunctions + 'Get-RemoteMgmtLog'
Export-ModuleMember -Function $moduleExports
