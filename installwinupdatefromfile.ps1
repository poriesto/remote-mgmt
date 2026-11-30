<#
.SYNOPSIS
    Массовая установка автономного обновления Windows (.msu) на удалённые компьютеры.

.DESCRIPTION
    Сценарий берёт список компьютеров из файла, группы Active Directory или из домена
    и устанавливает обновление через модуль remotemgmt: копирует MSU на компьютер,
    распаковывает его и добавляет CAB-пакет через DISM.
    Список очищается от пустых строк, комментариев и дубликатов, недоступные по WinRM
    компьютеры отсеиваются до установки. Итог выводится сводкой и сохраняется в CSV.

.PARAMETER UpdateFilePath
    Локальный путь к файлу обновления .msu или к папке с файлами .msu.
    Для папки версия Windows должна быть указана в имени файла (например,
    update-1809.msu и update-21H2.msu). Файл передаётся по WinRM.

.PARAMETER ComputerListFile
    Файл со списком компьютеров: UTF-8, один компьютер на строку, строки с # — комментарии.

.PARAMETER AdGroupName
    Имя группы Active Directory. Вложенные группы учитываются.

.PARAMETER AllComputers
    Все включённые клиентские компьютеры домена (фильтр Enabled и Windows).

.PARAMETER TimeoutSeconds
    Предельное время распаковки MSU или установки каждого CAB, секунд. По умолчанию 1800.

.PARAMETER LogPath
    Путь к JSONL-журналу модуля remote-mgmt.

.PARAMETER SkipVerification
    Не проверять наличие KB через Get-HotFix после установки.

.PARAMETER DryRun
    Проверить доступность компьютеров, определить версию Windows и выбрать MSU-файл,
    не копируя и не устанавливая обновление. Результат проверки сохраняется в CSV.

.EXAMPLE
    .\installwinupdatefromfile.ps1 -UpdateFilePath C:\Updates -AdGroupName Workstations

.EXAMPLE
    .\installwinupdatefromfile.ps1 -UpdateFilePath .\Updates -ComputerListFile .\computers.txt -DryRun
#>
#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param (
    [string]$UpdateFilePath,

    [string]$ComputerListFile,

    [string]$AdGroupName,

    [switch]$AllComputers,

    [ValidateRange(1, 86400)]
    [int]$TimeoutSeconds = 1800,

    [string]$LogPath,

    [switch]$SkipVerification,

    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'remotemgmt.psm1') -Force

if (-not [string]::IsNullOrWhiteSpace($LogPath)) {
    $env:REMOTEMGMT_LOG_PATH = $LogPath
}

function Read-ValidatedPath {
    param (
        [Parameter(Mandatory)]
        [string]$Prompt,

        [string]$Extension,

        [switch]$AllowDirectory
    )

    do {
        $path = (Read-Host $Prompt).Trim().Trim('"', "'")
        if (-not $path) {
            Write-Host 'Путь не указан.' -ForegroundColor Red
            continue
        }
        if (-not (Test-Path -LiteralPath $path)) {
            Write-Host "Файл не найден: $path" -ForegroundColor Red
            continue
        }
        if ((Test-Path -LiteralPath $path -PathType Container) -and -not $AllowDirectory) {
            Write-Host "Ожидается файл, получена папка: $path" -ForegroundColor Red
            continue
        }
        if ($Extension -and -not (Test-Path -LiteralPath $path -PathType Container) -and
            [System.IO.Path]::GetExtension($path) -ne $Extension) {
            Write-Host "Ожидается файл $Extension, получено: $path" -ForegroundColor Red
            continue
        }
        return (Resolve-Path -LiteralPath $path).Path
    } while ($true)
}

function Select-ComputerSource {
    do {
        Write-Host 'Выберите источник списка компьютеров:' -ForegroundColor Yellow
        Write-Host ' 1. Файл со списком компьютеров' -ForegroundColor Cyan
        Write-Host ' 2. Группа Active Directory (с вложенными группами)' -ForegroundColor Cyan
        Write-Host ' 3. Все клиентские компьютеры домена' -ForegroundColor Cyan
        $choice = (Read-Host 'Номер (1-3)').Trim()
    } until ($choice -in @('1', '2', '3'))

    return $choice
}

function Get-TargetComputer {
    param (
        [string]$ListFile,
        [string]$Group,
        [switch]$All
    )

    if ($ListFile) {
        if (-not (Test-Path -LiteralPath $ListFile -PathType Leaf)) {
            throw "Файл со списком компьютеров не найден: $ListFile"
        }

        return @(
            Get-Content -LiteralPath $ListFile -Encoding UTF8 |
                ForEach-Object { $_.Trim() } |
                Where-Object { $_ -and -not $_.StartsWith('#') } |
                Sort-Object -Unique
        )
    }

    if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
        throw 'Модуль ActiveDirectory недоступен. Установите RSAT-AD-PowerShell.'
    }
    Import-Module ActiveDirectory -ErrorAction Stop

    if ($Group) {
        return @(
            Get-ADGroupMember -Identity $Group -Recursive -ErrorAction Stop |
                Where-Object { $_.objectClass -eq 'computer' } |
                Select-Object -ExpandProperty Name |
                Sort-Object -Unique
        )
    }

    if ($All) {
        return @(
            Get-ADComputer -Filter 'Enabled -eq $true' -Properties OperatingSystem -ErrorAction Stop |
                Where-Object { $_.OperatingSystem -like 'Windows*' } |
                Select-Object -ExpandProperty Name |
                Sort-Object -Unique
        )
    }

    throw 'Источник списка компьютеров не задан.'
}

function New-ReportRow {
    param (
        [Parameter(Mandatory)]
        [string]$ComputerName,

        [Parameter(Mandatory)]
        [string]$Status,

        [bool]$Success = $false,

        $ExitCode = $null,

        [bool]$NeedsReboot = $false,

        $Verified = $null,

        [string]$Message = ''
    )

    [pscustomobject][ordered]@{
        ComputerName = $ComputerName
        Status       = $Status
        Success      = $Success
        ExitCode     = $ExitCode
        NeedsReboot  = $NeedsReboot
        Verified     = $Verified
        Message      = $Message
    }
}

function Get-UpdateFileForWindowsRelease {
    param (
        [Parameter(Mandatory)]
        [string]$UpdateSourcePath,

        [Parameter(Mandatory)]
        [string]$WindowsRelease
    )

    if (-not (Test-Path -LiteralPath $UpdateSourcePath -PathType Container)) {
        return $UpdateSourcePath
    }

    $matchingFiles = @(
        Get-ChildItem -LiteralPath $UpdateSourcePath -File -Filter '*.msu' |
            Where-Object { $_.BaseName -match [regex]::Escape($WindowsRelease) }
    )

    if ($matchingFiles.Count -eq 0) {
        throw "В папке '$UpdateSourcePath' не найден MSU-файл для Windows $WindowsRelease."
    }
    if ($matchingFiles.Count -gt 1) {
        throw "В папке '$UpdateSourcePath' найдено несколько MSU-файлов для Windows ${WindowsRelease}: $($matchingFiles.Name -join ', ')."
    }

    return $matchingFiles[0].FullName
}

$logRoot = if ($env:ProgramData) { $env:ProgramData } else { $HOME }
$effectiveLogPath = if ([string]::IsNullOrWhiteSpace($env:REMOTEMGMT_LOG_PATH)) {
    Join-Path (Join-Path $logRoot 'RemoteMgmt') 'remote-mgmt.jsonl'
}
else {
    $env:REMOTEMGMT_LOG_PATH
}
Write-Host "Журнал операций: $effectiveLogPath" -ForegroundColor Yellow

# --- Файл обновления проверяем до опроса списка компьютеров ---
if (-not $UpdateFilePath) {
    $UpdateFilePath = Read-ValidatedPath -Prompt 'Путь к файлу обновления (.msu) или папке с файлами' `
        -Extension '.msu' -AllowDirectory
}
if (-not (Test-Path -LiteralPath $UpdateFilePath)) {
    throw "Файл обновления не найден: $UpdateFilePath"
}
$UpdateFilePath = (Resolve-Path -LiteralPath $UpdateFilePath).Path
if (Test-Path -LiteralPath $UpdateFilePath -PathType Container) {
    if (-not (Get-ChildItem -LiteralPath $UpdateFilePath -File -Filter '*.msu')) {
        throw "В папке с обновлениями не найдено файлов .msu: $UpdateFilePath"
    }
}
elseif ([System.IO.Path]::GetExtension($UpdateFilePath) -ne '.msu') {
    throw "Ожидается файл .msu или папка с файлами .msu: $UpdateFilePath"
}

# --- Источник списка компьютеров ---
if (-not ($ComputerListFile -or $AdGroupName -or $AllComputers)) {
    switch (Select-ComputerSource) {
        '1' { $ComputerListFile = Read-ValidatedPath -Prompt 'Путь к файлу со списком компьютеров' }
        '2' {
            do {
                $AdGroupName = (Read-Host 'Имя группы Active Directory').Trim()
            } until ($AdGroupName)
        }
        '3' { $AllComputers = $true }
    }
}

$computers = @(Get-TargetComputer -ListFile $ComputerListFile -Group $AdGroupName -All:$AllComputers)

if ($computers.Count -eq 0) {
    Write-Warning 'Список компьютеров пуст, обрабатывать нечего.'
    return
}

Write-Host "Компьютеров к обработке: $($computers.Count)" -ForegroundColor Yellow

if ($DryRun) {
    Write-Host 'Режим DryRun: установка и копирование файлов отключены.' -ForegroundColor Yellow
}
else {
    # Одно подтверждение на всю пачку вместо запроса по каждому компьютеру
    if (-not $PSCmdlet.ShouldProcess(("{0} компьютеров" -f $computers.Count), "Установка $UpdateFilePath")) {
        return
    }
}

$rows = New-Object System.Collections.Generic.List[object]
$index = 0

foreach ($computer in $computers) {
    $index++
    Write-Progress -Activity 'Установка обновления' -Status $computer `
        -PercentComplete ([int](100 * $index / $computers.Count))

    # Test-WSMan проверяет именно WinRM, а не ICMP, который часто заблокирован
    $reachable = $false
    try {
        $null = Test-WSMan -ComputerName $computer -ErrorAction Stop
        $reachable = $true
    }
    catch {
        Write-Verbose "WinRM недоступен: $computer - $($_.Exception.Message)"
    }

    if (-not $reachable) {
        Write-Host ("{0,-20} недоступен (WinRM)" -f $computer) -ForegroundColor Red
        $rows.Add((New-ReportRow -ComputerName $computer -Status 'Unreachable' -Message 'WinRM недоступен'))
        continue
    }

    $windowsBuild = Get-WinBuild -ComputerName $computer
    if (-not $windowsBuild) {
        $message = 'Не удалось определить версию Windows.'
        Write-Host ("{0,-20} ошибка: {1}" -f $computer, $message) -ForegroundColor Red
        $rows.Add((New-ReportRow -ComputerName $computer -Status 'VersionDetectionFailed' -Message $message))
        continue
    }

    $productName = [string]$windowsBuild.ProductName
    $supportedReleases = @('1809', '21H2')
    $displayVersion = [string]$windowsBuild.DisplayVersion
    $releaseId = [string]$windowsBuild.ReleaseId
    $windowsRelease = if ($displayVersion -in $supportedReleases) {
        $displayVersion
    }
    elseif ($releaseId -in $supportedReleases) {
        $releaseId
    }
    else {
        $null
    }

    if ($productName -notmatch 'Windows 10' -or -not $windowsRelease) {
        $versionDescription = if ($windowsRelease) { $windowsRelease } else { 'неизвестный выпуск' }
        $message = "Версия не поддерживается: $productName, $versionDescription."
        Write-Host ("{0,-20} пропуск: {1}" -f $computer, $message) -ForegroundColor Red
        $rows.Add((New-ReportRow -ComputerName $computer -Status 'UnsupportedWindowsVersion' -Message $message))
        continue
    }

    try {
        $selectedUpdatePath = Get-UpdateFileForWindowsRelease `
            -UpdateSourcePath $UpdateFilePath `
            -WindowsRelease $windowsRelease
    }
    catch {
        Write-Host ("{0,-20} ошибка: {1}" -f $computer, $_.Exception.Message) -ForegroundColor Red
        $rows.Add((New-ReportRow -ComputerName $computer -Status 'UpdateSelectionFailed' -Message $_.Exception.Message))
        continue
    }

    if ($DryRun) {
        $message = "Обнаружена Windows 10 $windowsRelease; выбран файл: $selectedUpdatePath. Установка не выполнялась."
        Write-Host ("{0,-20} DryRun: Windows 10 {1}; {2}" -f $computer, $windowsRelease, $selectedUpdatePath) `
            -ForegroundColor Cyan
        $rows.Add((New-ReportRow -ComputerName $computer -Status 'DryRun' -Success $true -Message $message))
        continue
    }

    try {
        $result = Install-WindowsUpdateOnRemotePC `
            -ComputerName $computer `
            -UpdatePath $selectedUpdatePath `
            -TimeoutSeconds $TimeoutSeconds `
            -SkipVerification:$SkipVerification
    }
    catch {
        Write-Host ("{0,-20} ошибка: {1}" -f $computer, $_.Exception.Message) -ForegroundColor Red
        $rows.Add((New-ReportRow -ComputerName $computer -Status 'Error' -Message $_.Exception.Message))
        continue
    }

    $color = if ($result.Success) { 'Green' } else { 'Red' }
    if ($result.Status -eq 'AccessDenied') {
        Write-Host ("{0,-20} {1}: {2}" -f $computer, $result.Status, $result.Message) -ForegroundColor $color
    }
    else {
        Write-Host ("{0,-20} {1}" -f $computer, $result.Status) -ForegroundColor $color
    }

    $rows.Add((New-ReportRow -ComputerName $computer `
                -Status $result.Status `
                -Success $result.Success `
                -ExitCode $result.ExitCode `
                -NeedsReboot $result.NeedsReboot `
                -Verified $result.Verified `
                -Message $result.Message))
}

Write-Progress -Activity 'Установка обновления' -Completed

$reportPath = Join-Path $PSScriptRoot ("update_result_{0}.csv" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
$rows | Export-Csv -LiteralPath $reportPath -NoTypeInformation -Encoding UTF8

$summary = $rows | Group-Object Status | Sort-Object Name | ForEach-Object { "$($_.Name): $($_.Count)" }
Write-Host ("Итого: {0}" -f ($summary -join '; ')) -ForegroundColor Yellow

$rebootComputers = @($rows | Where-Object { $_.NeedsReboot })
if ($rebootComputers.Count -gt 0) {
    Write-Host ("Требуется перезагрузка: {0}" -f ($rebootComputers.ComputerName -join ', ')) -ForegroundColor Yellow
}

Write-Host ("Отчёт сохранён: {0}" -f $reportPath) -ForegroundColor Yellow

$failed = @($rows | Where-Object { -not $_.Success })
if ($failed.Count -gt 0) {
    Write-Host ("Неуспешных компьютеров: {0}" -f $failed.Count) -ForegroundColor Red
    exit 1
}
