<#
.SYNOPSIS
    Массово удаляет точные записи прямых и обратных DNS-зон.

.DESCRIPTION
    Сценарий обнаруживает контроллеры домена и размещённые на них DNS-зоны,
    выбирает один доступный сервер для каждой зоны из CSV и удаляет только
    уникальные записи, совпавшие по зоне, имени, типу и данным.

.PARAMETER CsvPath
    CSV-файл со столбцами ZoneName, Name, RecordType и RecordData.

.EXAMPLE
    .\remove-dnsrecords.ps1 -CsvPath .\dns-records.csv -WhatIf

.EXAMPLE
    .\remove-dnsrecords.ps1 -CsvPath .\dns-records.csv -Confirm
#>
#Requires -Version 5.1
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param (
    [Parameter(Mandatory, Position = 0)]
    [string]$CsvPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'DnsRecordRemoval.Helpers.ps1')

try {
    $resolvedCsvPath = (Resolve-Path -LiteralPath $CsvPath -ErrorAction Stop).Path
    $manifest = @(Import-DnsRecordManifest -Path $resolvedCsvPath)
    $serverInventory = @(Get-DnsServerInventory)

    $invokeParameters = @{
        Manifest = $manifest
        ServerInventory = $serverInventory
    }
    if ($WhatIfPreference) {
        $invokeParameters.WhatIf = $true
    }
    if ($Confirm) {
        $invokeParameters.Confirm = $true
    }

    $results = @(Invoke-DnsRecordsRemoval @invokeParameters)
    $results

    $failedCount = @($results | Where-Object {
        $_.Status -in @('Failed', 'ZoneNotFound', 'RecordNotFound', 'Ambiguous', 'Skipped')
    }).Count
    $removedCount = @($results | Where-Object Status -eq 'Removed').Count
    $previewCount = @($results | Where-Object Status -eq 'WhatIf').Count
    Write-Host "Итого: удалено $removedCount; предварительный просмотр $previewCount; ошибок/пропусков $failedCount." `
        -ForegroundColor $(if ($failedCount -gt 0) { 'Yellow' } else { 'Green' })
}
catch {
    Write-Error "Не удалось выполнить обработку DNS-записей: $($_.Exception.Message)"
}
