#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    . (Join-Path $PSScriptRoot '../DnsRecordRemoval.Helpers.ps1')

    function Get-DnsServerResourceRecord {
        throw 'Get-DnsServerResourceRecord must be mocked in these tests.'
    }

    function Remove-DnsServerResourceRecord {
        throw 'Remove-DnsServerResourceRecord must be mocked in these tests.'
    }
}

Describe 'Import-DnsRecordManifest' {
    It 'imports the required exact selectors and trims values' {
        $path = Join-Path $TestDrive 'records.csv'
        @'
ZoneName,Name,RecordType,RecordData
example.test,host,A,192.0.2.10
'@ | Set-Content -LiteralPath $path -Encoding UTF8

        $manifest = @(Import-DnsRecordManifest -Path $path)

        $manifest | Should -HaveCount 1
        $manifest[0].ZoneName | Should -Be 'example.test'
        $manifest[0].RecordData | Should -Be '192.0.2.10'
    }

    It 'rejects missing columns, empty selectors, and duplicate selectors' {
        $path = Join-Path $TestDrive 'invalid.csv'
        'ZoneName,Name,RecordType' | Set-Content -LiteralPath $path -Encoding UTF8
        { Import-DnsRecordManifest -Path $path } | Should -Throw '*отсутствуют обязательные столбцы*'

        @'
ZoneName,Name,RecordType,RecordData
example.test,host,A,
'@ | Set-Content -LiteralPath $path -Encoding UTF8
        { Import-DnsRecordManifest -Path $path } | Should -Throw '*не может быть пустым*'

        @'
ZoneName,Name,RecordType,RecordData
example.test,host,A,192.0.2.10
example.test,host,A,192.0.2.10
'@ | Set-Content -LiteralPath $path -Encoding UTF8
        { Import-DnsRecordManifest -Path $path } | Should -Throw '*повторяется селектор*'
    }
}

Describe 'DNS server and record selection' {
    It 'selects the first discovered server hosting the requested zone, ignoring case' {
        $inventory = @(
            [pscustomobject]@{ ComputerName = 'dc01.example.test'; Zones = @('example.test') }
            [pscustomobject]@{ ComputerName = 'dc02.example.test'; Zones = @('example.test', '2.0.192.in-addr.arpa') }
        )

        Get-DnsServerForZone -ZoneName 'EXAMPLE.TEST' -ServerInventory $inventory |
            Should -Be 'dc01.example.test'
        Get-DnsServerForZone -ZoneName 'missing.test' -ServerInventory $inventory |
            Should -BeNullOrEmpty
    }

    It 'matches records by owner, type, and exact data while allowing DNS-name casing differences' {
        $records = @(
            [pscustomobject]@{
                HostName = 'host'
                RecordType = 'A'
                RecordData = [pscustomobject]@{ IPv4Address = '192.0.2.10' }
            }
            [pscustomobject]@{
                HostName = 'host'
                RecordType = 'A'
                RecordData = [pscustomobject]@{ IPv4Address = '192.0.2.11' }
            }
        )
        $selector = [pscustomobject]@{
            Name = 'HOST'
            RecordType = 'a'
            RecordData = '192.0.2.10'
        }

        $matches = @(Get-DnsRecordMatches -Records $records -Selector $selector)

        $matches | Should -HaveCount 1
        $matches[0].RecordData.IPv4Address | Should -Be '192.0.2.10'
    }

    It 'matches TXT data case-sensitively' {
        $records = @(
            [pscustomobject]@{
                HostName = 'host'
                RecordType = 'TXT'
                RecordData = [pscustomobject]@{ DescriptiveText = @('CaseSensitive') }
            }
        )
        $selector = [pscustomobject]@{
            Name = 'host'
            RecordType = 'TXT'
            RecordData = 'casesensitive'
        }

        Get-DnsRecordMatches -Records $records -Selector $selector | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-DnsRecordsRemoval' {
    BeforeEach {
        $script:selector = [pscustomobject]@{
            ZoneName = 'example.test'
            Name = 'host'
            RecordType = 'A'
            RecordData = '192.0.2.10'
        }
        $script:inventory = @(
            [pscustomobject]@{ ComputerName = 'dc01.example.test'; Zones = @('example.test') }
        )
        $script:matchingRecord = [pscustomobject]@{
            HostName = 'host'
            RecordType = 'A'
            RecordData = [pscustomobject]@{ IPv4Address = '192.0.2.10' }
        }

        Mock Get-DnsServerResourceRecord { $script:matchingRecord }
        Mock Remove-DnsServerResourceRecord {}
    }

    It 'does not remove records during WhatIf' {
        $result = @(Invoke-DnsRecordsRemoval -Manifest @($script:selector) `
            -ServerInventory $script:inventory -WhatIf -Confirm:$false)

        $result[0].Status | Should -Be 'WhatIf'
        Should -Invoke Remove-DnsServerResourceRecord -Times 0 -Exactly
    }

    It 'does not remove a record when exact data is absent or matching is ambiguous' {
        Mock Get-DnsServerResourceRecord { @() }
        $missing = @(Invoke-DnsRecordsRemoval -Manifest @($script:selector) `
            -ServerInventory $script:inventory -Confirm:$false)
        $missing[0].Status | Should -Be 'RecordNotFound'

        Mock Get-DnsServerResourceRecord { @($script:matchingRecord, $script:matchingRecord) }
        $ambiguous = @(Invoke-DnsRecordsRemoval -Manifest @($script:selector) `
            -ServerInventory $script:inventory -Confirm:$false)
        $ambiguous[0].Status | Should -Be 'Ambiguous'
        Should -Invoke Remove-DnsServerResourceRecord -Times 0 -Exactly
    }

    It 'does not remove records when the zone is absent from discovered servers' {
        $inventoryWithoutZone = @(
            [pscustomobject]@{ ComputerName = 'dc01.example.test'; Zones = @('other.test') }
        )

        $result = @(Invoke-DnsRecordsRemoval -Manifest @($script:selector) `
            -ServerInventory $inventoryWithoutZone -Confirm:$false)

        $result[0].Status | Should -Be 'ZoneNotFound'
        Should -Invoke Get-DnsServerResourceRecord -Times 0 -Exactly
        Should -Invoke Remove-DnsServerResourceRecord -Times 0 -Exactly
    }

    It 'removes one exact record from only one DNS server' {
        $result = @(Invoke-DnsRecordsRemoval -Manifest @($script:selector) `
            -ServerInventory $script:inventory -Confirm:$false)

        $result[0].Message | Should -Be 'DNS-запись удалена.'
        $result[0].Status | Should -Be 'Removed'
        $result[0].Server | Should -Be 'dc01.example.test'
        Should -Invoke Remove-DnsServerResourceRecord -Times 1 -Exactly
    }
}
