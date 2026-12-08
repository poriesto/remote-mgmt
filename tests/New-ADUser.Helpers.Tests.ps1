#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    . (Join-Path $PSScriptRoot '../New-ADUser.Helpers.ps1')
}

Describe 'New-ADUserProvisioningData' {
    It 'maps the name, e-mail, and requested fixed attributes' {
        $result = New-ADUserProvisioningData `
            -LastName 'Иванов' `
            -FirstName 'Иван' `
            -MiddleName 'Иванович' `
            -Email 'ivanov.i@ckbm.ru' `
            -JobTitle 'Инженер' `
            -Department 'Разработка' `
            -EmployeeID '00123'

        $result.Surname | Should -Be 'Иванов'
        $result.GivenName | Should -Be 'Иван Иванович'
        $result.FullName | Should -Be 'Иванов Иван Иванович'
        $result.SamAccountName | Should -Be 'ivanov.i'
        $result.UserPrincipalName | Should -Be 'ivanov.i@ckbm.ru'
        $result.Email | Should -Be 'ivanov.i@ckbm.ru'
        $result.Company | Should -Be 'ЦКБМ'
        $result.EmployeeType | Should -Be 'Основные'
        $result.Path | Should -Be 'OU=New Object,OU=Domain Object,DC=atom,DC=local'
    }

    It 'omits an empty middle name from the full and given names' {
        $result = New-ADUserProvisioningData `
            -LastName 'Иванов' `
            -FirstName 'Иван' `
            -MiddleName ' ' `
            -Email 'ivanov@ckbm.ru' `
            -JobTitle 'Инженер' `
            -Department 'Разработка' `
            -EmployeeID '123'

        $result.GivenName | Should -Be 'Иван'
        $result.FullName | Should -Be 'Иванов Иван'
    }

    It 'rejects an e-mail outside the required domain' {
        {
            New-ADUserProvisioningData `
                -LastName 'Иванов' `
                -FirstName 'Иван' `
                -Email 'ivanov@example.org' `
                -JobTitle 'Инженер' `
                -Department 'Разработка' `
                -EmployeeID '123'
        } | Should -Throw '*@ckbm.ru*'
    }

    It 'rejects a login that exceeds the SamAccountName limit' {
        {
            New-ADUserProvisioningData `
                -LastName 'Иванов' `
                -FirstName 'Иван' `
                -Email 'more-than-twenty-characters@ckbm.ru' `
                -JobTitle 'Инженер' `
                -Department 'Разработка' `
                -EmployeeID '123'
        } | Should -Throw '*не более 20*'
    }
}

Describe 'New-ADUserPassword' {
    It 'generates a 15-character password with all required character classes' {
        $password = New-ADUserPassword

        $password.Length | Should -Be 15
        $password | Should -Match '[a-z]'
        $password | Should -Match '[A-Z]'
        $password | Should -Match '[0-9]'
        $password | Should -Match '[!@#$%^&*()_\-=\+\[\]{};:,.?]'
    }

    It 'honors selected character classes, password length, and digit ranges' {
        $password = New-ADUserPassword `
            -Length 23 `
            -IncludeLowercase $false `
            -IncludeUppercase $true `
            -IncludeDigits $true `
            -IncludeSpecialCharacters $false `
            -DigitCharacters '3456' `
            -MinimumDigitValue 3 `
            -MaximumDigitValue 6 `
            -MinimumDigitCount 4 `
            -MaximumDigitCount 7

        $password.Length | Should -Be 23
        $password | Should -Match '^[A-Z3-6]+$'
        $digitCount = ([regex]::Matches($password, '[0-9]')).Count
        $digitCount | Should -BeIn @(4, 5, 6, 7)
    }

    It 'generates only the selected digits when digits are the only enabled class' {
        $password = New-ADUserPassword `
            -IncludeLowercase $false `
            -IncludeUppercase $false `
            -IncludeDigits $true `
            -IncludeSpecialCharacters $false `
            -DigitCharacters '234' `
            -MinimumDigitCount 1 `
            -MaximumDigitCount 15

        $password.Length | Should -Be 15
        $password | Should -Match '^[2-4]{15}$'
    }

    It 'uses custom character sets for every selected class' {
        $password = New-ADUserPassword `
            -Length 20 `
            -LowercaseCharacters 'abc' `
            -UppercaseCharacters 'XYZ' `
            -DigitCharacters '024' `
            -SpecialCharacters '!?' `
            -MinimumDigitCount 2 `
            -MaximumDigitCount 4

        $password.Length | Should -Be 20
        $password | Should -Match '^[abcXYZ024!?]+$'
        $password | Should -Match '[abc]'
        $password | Should -Match '[XYZ]'
        $password | Should -Match '[!?]'
        $digitCount = ([regex]::Matches($password, '[0-9]')).Count
        $digitCount | Should -BeIn @(2, 3, 4)
    }

    It 'rejects configurations without any enabled character class' {
        {
            New-ADUserPassword `
                -IncludeLowercase $false `
                -IncludeUppercase $false `
                -IncludeDigits $false `
                -IncludeSpecialCharacters $false
        } | Should -Throw '*Выберите хотя бы один тип символов*'
    }

    It 'rejects digit counts that cannot fit alongside the enabled character classes' {
        {
            New-ADUserPassword -MinimumDigitCount 13 -MaximumDigitCount 15
        } | Should -Throw '*Длина пароля недостаточна*'
    }

    It 'rejects characters that do not belong to their configured class' {
        {
            New-ADUserPassword -DigitCharacters 'a3'
        } | Should -Throw '*не относящиеся к выбранному типу*'
    }

    It 'rejects a digit set with no values in the selected range' {
        {
            New-ADUserPassword -DigitCharacters '012' -MinimumDigitValue 5 -MaximumDigitValue 9
        } | Should -Throw '*не содержит значений из выбранного диапазона*'
    }

    It 'rejects a digit range where the start exceeds the end' {
        {
            New-ADUserPassword -MinimumDigitValue 8 -MaximumDigitValue 3
        } | Should -Throw '*Начало диапазона цифр*'
    }

    It 'rejects duplicate characters within a configured set' {
        {
            New-ADUserPassword -LowercaseCharacters 'aabc'
        } | Should -Throw '*повторяющиеся символы*'
    }

    It 'rejects an empty enabled character set' {
        {
            New-ADUserPassword -LowercaseCharacters ''
        } | Should -Throw '*не может быть пустым*'
    }
}

Describe 'ConvertTo-ADUserResultCsvLines' {
    It 'formats the result as UTF-8-ready CSV with the required columns' {
        $lines = @(ConvertTo-ADUserResultCsvLines -FullName 'Иванов Иван' -SamAccountName 'ivanov' -Password 'Abcdefg1!234567')

        $lines.Count | Should -Be 2
        $lines[0] | Should -Be '"ФИО","ADLogin","PASSWORD"'
        $lines[1] | Should -Be '"Иванов Иван","ivanov","Abcdefg1!234567"'
    }

    It 'escapes quotes in names according to CSV rules' {
        $lines = @(ConvertTo-ADUserResultCsvLines -FullName 'Иванов "Иван"' -SamAccountName 'ivanov' -Password 'Abcdefg1!234567')

        $lines[1] | Should -Be '"Иванов ""Иван""","ivanov","Abcdefg1!234567"'
    }
}

Describe 'Add-ADUserCreationResult' {
    It 'creates a UTF-8 CSV and appends subsequent users without duplicating the header' {
        Mock Set-ADUserCreationFileAcl {}
        $path = Join-Path ([System.IO.Path]::GetTempPath()) "AD-Create-$([guid]::NewGuid().ToString('N')).csv"

        try {
            Add-ADUserCreationResult -Path $path -FullName 'Иванов Иван' -SamAccountName 'ivanov' -Password 'Abcdefg1!234567'
            Add-ADUserCreationResult -Path $path -FullName 'Петров Петр' -SamAccountName 'petrov' -Password 'Abcdefg1!234568'

            $content = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
            $content | Should -Match 'ФИО'
            $rows = @(Import-Csv -LiteralPath $path)
            $rows.Count | Should -Be 2
            $rows[0].ФИО | Should -Be 'Иванов Иван'
            $rows[1].ADLogin | Should -Be 'petrov'
            $rows[1].PASSWORD | Should -Be 'Abcdefg1!234568'
        }
        finally {
            if (Test-Path -LiteralPath $path) {
                Remove-Item -LiteralPath $path -Force
            }
        }
    }

    It 'rejects an existing result file with an unexpected header' {
        Mock Set-ADUserCreationFileAcl {}
        $path = Join-Path ([System.IO.Path]::GetTempPath()) "AD-Create-$([guid]::NewGuid().ToString('N')).csv"

        try {
            [System.IO.File]::WriteAllText($path, "Unexpected,Header`n")

            {
                Add-ADUserCreationResult -Path $path -FullName 'Иванов Иван' -SamAccountName 'ivanov' -Password 'Abcdefg1!234567'
            } | Should -Throw '*заголовок CSV*'
        }
        finally {
            if (Test-Path -LiteralPath $path) {
                Remove-Item -LiteralPath $path -Force
            }
        }
    }
}
