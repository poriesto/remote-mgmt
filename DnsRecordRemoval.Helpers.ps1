function Import-DnsRecordManifest {
    param (
        [Parameter(Mandatory)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "CSV-файл не найден: $Path"
    }

    $requiredColumns = @('ZoneName', 'Name', 'RecordType', 'RecordData')
    $headerLine = Get-Content -LiteralPath $Path -TotalCount 1 -Encoding UTF8 -ErrorAction Stop
    if ([string]::IsNullOrWhiteSpace($headerLine)) {
        throw 'CSV-файл пуст или не содержит строки заголовка.'
    }
    $header = ConvertFrom-Csv -InputObject $headerLine -Header @('Column1', 'Column2', 'Column3', 'Column4') `
        -ErrorAction Stop
    $columns = @($header.PSObject.Properties.Value | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $missingColumns = @($requiredColumns | Where-Object { $_ -notin $columns })
    if ($missingColumns.Count -gt 0) {
        throw "В CSV отсутствуют обязательные столбцы: $($missingColumns -join ', ')."
    }

    $rows = @(Import-Csv -LiteralPath $Path -Encoding UTF8 -ErrorAction Stop)
    if ($rows.Count -eq 0) {
        throw 'CSV не содержит записей DNS для обработки.'
    }

    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    $validatedRows = New-Object 'System.Collections.Generic.List[object]'
    for ($index = 0; $index -lt $rows.Count; $index++) {
        $row = $rows[$index]
        $values = @{}
        foreach ($column in $requiredColumns) {
            $values[$column] = ([string]$row.$column).Trim()
            if ([string]::IsNullOrWhiteSpace($values[$column])) {
                throw "Строка CSV $($index + 2): поле '$column' не может быть пустым."
            }
        }

        $recordDataKey = if ($values.RecordType -ieq 'TXT') {
            $values.RecordData
        }
        else {
            $values.RecordData.ToUpperInvariant()
        }
        $key = @(
            $values.ZoneName.ToUpperInvariant(),
            $values.Name.ToUpperInvariant(),
            $values.RecordType.ToUpperInvariant(),
            $recordDataKey
        ) -join [char]0
        if (-not $seen.Add([string]$key)) {
            throw "Строка CSV $($index + 2): повторяется селектор записи DNS."
        }

        $validatedRows.Add([pscustomobject]$values)
    }

    return $validatedRows.ToArray()
}

function Get-DnsServerInventory {
    if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
        throw 'Модуль ActiveDirectory недоступен. Установите RSAT-AD-PowerShell.'
    }
    if (-not (Get-Module -ListAvailable -Name DnsServer)) {
        throw 'Модуль DnsServer недоступен. Установите RSAT DNS Server Tools.'
    }

    Import-Module ActiveDirectory -ErrorAction Stop
    Import-Module DnsServer -ErrorAction Stop

    $domainControllers = @(
        Get-ADDomainController -Filter * -ErrorAction Stop |
            Select-Object -ExpandProperty HostName |
            Sort-Object -Unique
    )
    if ($domainControllers.Count -eq 0) {
        throw 'В Active Directory не обнаружены контроллеры домена.'
    }

    $inventory = New-Object 'System.Collections.Generic.List[object]'
    $failures = New-Object 'System.Collections.Generic.List[string]'
    foreach ($domainController in $domainControllers) {
        try {
            $zones = @(
                Get-DnsServerZone -ComputerName $domainController -ErrorAction Stop |
                    Select-Object -ExpandProperty ZoneName
            )
            $inventory.Add([pscustomobject]@{
                ComputerName = $domainController
                Zones        = $zones
            })
        }
        catch {
            $failures.Add("$domainController : $($_.Exception.Message)")
        }
    }

    if ($inventory.Count -eq 0) {
        throw "Не удалось получить DNS-зоны ни с одного контроллера домена. $($failures -join '; ')"
    }
    if ($failures.Count -gt 0) {
        Write-Warning "Не удалось опросить некоторые контроллеры домена: $($failures -join '; ')"
    }

    return $inventory.ToArray()
}

function Get-DnsRecordDataIdentity {
    param (
        [Parameter(Mandatory)]
        [object]$Record
    )

    $recordType = [string]$Record.RecordType
    $data = $Record.RecordData
    switch ($recordType.ToUpperInvariant()) {
        'A' { return [string]$data.IPv4Address }
        'AAAA' { return [string]$data.IPv6Address }
        'CNAME' { return [string]$data.HostNameAlias }
        'PTR' { return [string]$data.PtrDomainName }
        'NS' { return [string]$data.NameServer }
        'MX' { return ('{0} {1}' -f $data.Preference, $data.MailExchange) }
        'SRV' { return ('{0} {1} {2} {3}' -f $data.Priority, $data.Weight, $data.Port, $data.DomainName) }
        'TXT' { return (@($data.DescriptiveText) -join '') }
        'SOA' {
            return ('{0} {1} {2} {3} {4} {5} {6} {7}' -f `
                $data.SerialNumber, $data.PrimaryServer, $data.ResponsiblePerson,
                $data.RefreshInterval, $data.RetryDelay, $data.ExpireLimit,
                $data.MinimumTTL, $Record.TimeToLive)
        }
        default {
            return ConvertTo-Json -InputObject $data -Compress -Depth 10
        }
    }
}

function Get-DnsRecordMatches {
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Records,

        [Parameter(Mandatory)]
        [psobject]$Selector
    )

    return @(
        foreach ($record in $Records) {
            if ([string]$record.HostName -ine $Selector.Name -or
                [string]$record.RecordType -ine $Selector.RecordType) {
                continue
            }

            $recordData = Get-DnsRecordDataIdentity -Record $record
            $dataMatches = if ($Selector.RecordType -ieq 'TXT') {
                $recordData -ceq $Selector.RecordData
            }
            else {
                $recordData -ieq $Selector.RecordData
            }
            if ($dataMatches) {
                $record
            }
        }
    )
}

function Get-DnsServerForZone {
    param (
        [Parameter(Mandatory)]
        [string]$ZoneName,

        [Parameter(Mandatory)]
        [object[]]$ServerInventory
    )

    foreach ($server in $ServerInventory) {
        if (@($server.Zones) -icontains $ZoneName) {
            return $server.ComputerName
        }
    }

    return $null
}

function Invoke-DnsRecordsRemoval {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    param (
        [Parameter(Mandatory)]
        [object[]]$Manifest,

        [Parameter(Mandatory)]
        [object[]]$ServerInventory
    )

    foreach ($selector in $Manifest) {
        $server = Get-DnsServerForZone -ZoneName $selector.ZoneName -ServerInventory $ServerInventory
        if ([string]::IsNullOrWhiteSpace($server)) {
            [pscustomobject]@{
                ZoneName = $selector.ZoneName
                Name = $selector.Name
                RecordType = $selector.RecordType
                RecordData = $selector.RecordData
                Server = $null
                Status = 'ZoneNotFound'
                Message = "Зона '$($selector.ZoneName)' не обнаружена на опрошенных DNS-серверах."
            }
            continue
        }

        try {
            $records = @(
                Get-DnsServerResourceRecord -ComputerName $server -ZoneName $selector.ZoneName `
                    -Name $selector.Name -ErrorAction Stop
            )
            $matches = @(Get-DnsRecordMatches -Records $records -Selector $selector)
            if ($matches.Count -eq 0) {
                [pscustomobject]@{
                    ZoneName = $selector.ZoneName
                    Name = $selector.Name
                    RecordType = $selector.RecordType
                    RecordData = $selector.RecordData
                    Server = $server
                    Status = 'RecordNotFound'
                    Message = 'Точное совпадение записи не найдено; удаление не выполнялось.'
                }
                continue
            }
            if ($matches.Count -gt 1) {
                [pscustomobject]@{
                    ZoneName = $selector.ZoneName
                    Name = $selector.Name
                    RecordType = $selector.RecordType
                    RecordData = $selector.RecordData
                    Server = $server
                    Status = 'Ambiguous'
                    Message = "Найдено несколько точных совпадений ($($matches.Count)); удаление не выполнялось."
                }
                continue
            }

            $target = "$server / $($selector.ZoneName) / $($selector.Name) $($selector.RecordType)"
            $action = "Удалить DNS-запись со значением '$($selector.RecordData)'"
            if (-not $PSCmdlet.ShouldProcess($target, $action)) {
                [pscustomobject]@{
                    ZoneName = $selector.ZoneName
                    Name = $selector.Name
                    RecordType = $selector.RecordType
                    RecordData = $selector.RecordData
                    Server = $server
                    Status = if ($WhatIfPreference) { 'WhatIf' } else { 'Skipped' }
                    Message = 'Удаление не выполнялось.'
                }
                continue
            }

            Remove-DnsServerResourceRecord -ComputerName $server -ZoneName $selector.ZoneName `
                -InputObject $matches[0] -Force -ErrorAction Stop
            [pscustomobject]@{
                ZoneName = $selector.ZoneName
                Name = $selector.Name
                RecordType = $selector.RecordType
                RecordData = $selector.RecordData
                Server = $server
                Status = 'Removed'
                Message = 'DNS-запись удалена.'
            }
        }
        catch {
            [pscustomobject]@{
                ZoneName = $selector.ZoneName
                Name = $selector.Name
                RecordType = $selector.RecordType
                RecordData = $selector.RecordData
                Server = $server
                Status = 'Failed'
                Message = $_.Exception.Message
            }
        }
    }
}
