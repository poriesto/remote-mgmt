#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    . (Join-Path $PSScriptRoot '../Find-PCbyUser.Helpers.ps1')

    function Get-ADComputer {
        param (
            $Filter,
            [string[]]$Properties
        )
        throw 'Get-ADComputer must be mocked in these tests.'
    }
}

Describe 'Find-PCbyUser.Helpers.ps1' {
    It 'finds a computer by LastLogonUser' {
        Mock Get-ADComputer {
            [pscustomobject]@{ Name = 'pc01'; LastLogonUser = 'ivanov' }
        }

        $result = Find-PCbyUser -Username 'ivanov'

        $result | Should -Be 'pc01'
        Should -Invoke Get-ADComputer -Times 1 -Exactly -ParameterFilter {
            $Properties -contains 'LastLogonUser'
        }
    }

    It 'returns false when the LastLogonUser search fails' {
        Mock Get-ADComputer { throw 'Active Directory unavailable' }

        $result = Find-PCbyUser -Username 'ivanov'

        $result | Should -Be $false
    }

    It 'finds computers by a username in Description' {
        Mock Get-ADComputer {
            [pscustomobject]@{ Name = 'pc01'; Description = 'Last logged-on user: ivanov' }
            [pscustomobject]@{ Name = 'pc02'; Description = 'ivanov - office workstation' }
        }

        $result = @(Find-PCbyUserInDescription -Username 'ivanov')

        $result | Should -Be @('pc01', 'pc02')
        Should -Invoke Get-ADComputer -Times 1 -Exactly -ParameterFilter {
            $Properties -contains 'Description'
        }
    }

    It 'returns false when the Description search fails' {
        Mock Get-ADComputer { throw 'Active Directory unavailable' }

        $result = Find-PCbyUserInDescription -Username 'ivanov'

        $result | Should -Be $false
    }
}
