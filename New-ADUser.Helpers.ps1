Set-StrictMode -Version Latest

function New-ADUserProvisioningData {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$LastName,
        [Parameter(Mandatory)]
        [string]$FirstName,
        [string]$MiddleName,
        [Parameter(Mandatory)]
        [string]$Email,
        [Parameter(Mandatory)]
        [string]$JobTitle,
        [Parameter(Mandatory)]
        [string]$Department,
        [Parameter(Mandatory)]
        [string]$EmployeeID
    )

    $requiredFields = @(
        @{ Name = 'Фамилия'; Value = $LastName }
        @{ Name = 'Имя'; Value = $FirstName }
        @{ Name = 'Электронная почта'; Value = $Email }
        @{ Name = 'Должность'; Value = $JobTitle }
        @{ Name = 'Отдел'; Value = $Department }
        @{ Name = 'Табельный номер'; Value = $EmployeeID }
    )
    foreach ($field in $requiredFields) {
        if ([string]::IsNullOrWhiteSpace($field.Value)) {
            throw "Заполните поле «$($field.Name)»."
        }
    }

    $lastName = $LastName.Trim()
    $firstName = $FirstName.Trim()
    $middleName = $MiddleName.Trim()
    $emailAddress = $Email.Trim()
    $jobTitleValue = $JobTitle.Trim()
    $departmentValue = $Department.Trim()
    $employeeIdValue = $EmployeeID.Trim()

    if ($emailAddress -notmatch '^(?<SamAccountName>[A-Za-z0-9._-]{1,20})@ckbm\.ru$') {
        throw 'Укажите e-mail в домене @ckbm.ru; часть до @ должна содержать не более 20 латинских букв, цифр, точек, дефисов или символов подчёркивания.'
    }

    $samAccountName = $Matches.SamAccountName
    $givenName = @($firstName, $middleName | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join ' '
    $fullName = "$lastName $givenName"

    return [pscustomobject][ordered]@{
        Surname          = $lastName
        GivenName        = $givenName
        FullName         = $fullName
        SamAccountName   = $samAccountName
        UserPrincipalName = $emailAddress
        Email            = $emailAddress
        Title            = $jobTitleValue
        Department       = $departmentValue
        Company          = 'ЦКБМ'
        EmployeeID       = $employeeIdValue
        EmployeeType     = 'Основные'
        Path             = 'OU=New Object,OU=Domain Object,DC=atom,DC=local'
    }
}

function Get-ADUserRandomIndex {
    param (
        [Parameter(Mandatory)]
        [System.Security.Cryptography.RandomNumberGenerator]$RandomSource,
        [Parameter(Mandatory)]
        [ValidateRange(1, 256)]
        [int]$Maximum
    )

    $limit = [int]([math]::Floor(256 / $Maximum) * $Maximum)
    $bytes = [byte[]]::new(1)
    do {
        $RandomSource.GetBytes($bytes)
    } while ([int]$bytes[0] -ge $limit)

    return [int]$bytes[0] % $Maximum
}

function Assert-ADUserPasswordCharacterSet {
    param (
        [Parameter(Mandatory)]
        [string]$Name,
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Characters,
        [Parameter(Mandatory)]
        [ValidateSet('Lowercase', 'Uppercase', 'Digits', 'Special')]
        [string]$CharacterClass
    )

    if ([string]::IsNullOrEmpty($Characters)) {
        throw "Набор символов «$Name» не может быть пустым."
    }
    if ($Characters.Length -gt 256) {
        throw "Набор символов «$Name» не может содержать более 256 символов."
    }

    $seenCharacters = [System.Collections.Generic.HashSet[char]]::new()
    foreach ($character in $Characters.ToCharArray()) {
        $characterCode = [int]$character
        $isAllowed = switch ($CharacterClass) {
            'Lowercase' { $characterCode -ge 97 -and $characterCode -le 122 }
            'Uppercase' { $characterCode -ge 65 -and $characterCode -le 90 }
            'Digits' { $characterCode -ge 48 -and $characterCode -le 57 }
            'Special' {
                $characterCode -ge 33 -and $characterCode -le 126 -and
                -not (
                    ($characterCode -ge 48 -and $characterCode -le 57) -or
                    ($characterCode -ge 65 -and $characterCode -le 90) -or
                    ($characterCode -ge 97 -and $characterCode -le 122)
                )
            }
        }
        if (-not $isAllowed) {
            throw "Набор символов «$Name» содержит символы, не относящиеся к выбранному типу."
        }
        if (-not $seenCharacters.Add($character)) {
            throw "Набор символов «$Name» не должен содержать повторяющиеся символы."
        }
    }
}

function New-ADUserPassword {
    [CmdletBinding()]
    param (
        [ValidateRange(15, 256)]
        [int]$Length = 15,
        [bool]$IncludeLowercase = $true,
        [bool]$IncludeUppercase = $true,
        [bool]$IncludeDigits = $true,
        [bool]$IncludeSpecialCharacters = $true,
        [ValidateRange(0, 9)]
        [int]$MinimumDigitValue = 0,
        [ValidateRange(0, 9)]
        [int]$MaximumDigitValue = 9,
        [string]$LowercaseCharacters = 'abcdefghijklmnopqrstuvwxyz',
        [string]$UppercaseCharacters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
        [string]$DigitCharacters = '0123456789',
        [string]$SpecialCharacters = '!@#$%^&*()-_=+[]{};:,.?',
        [ValidateRange(0, 256)]
        [int]$MinimumDigitCount = 1,
        [ValidateRange(0, 256)]
        [int]$MaximumDigitCount = 15
    )

    if (-not ($IncludeLowercase -or $IncludeUppercase -or $IncludeDigits -or $IncludeSpecialCharacters)) {
        throw 'Выберите хотя бы один тип символов для пароля.'
    }

    if ($IncludeDigits) {
        if ($MinimumDigitValue -gt $MaximumDigitValue) {
            throw 'Начало диапазона цифр не может быть больше его конца.'
        }
        if ($MinimumDigitCount -lt 1 -or $MinimumDigitCount -gt $MaximumDigitCount) {
            throw 'Укажите корректный диапазон количества цифр, начиная минимум с одной цифры.'
        }
        if ($MaximumDigitCount -gt $Length) {
            throw 'Максимальное количество цифр не может превышать длину пароля.'
        }
    }

    $nonDigitCharacterSets = [System.Collections.Generic.List[string]]::new()
    if ($IncludeLowercase) {
        Assert-ADUserPasswordCharacterSet -Name 'строчные буквы' -Characters $LowercaseCharacters -CharacterClass Lowercase
        $nonDigitCharacterSets.Add($LowercaseCharacters)
    }
    if ($IncludeUppercase) {
        Assert-ADUserPasswordCharacterSet -Name 'заглавные буквы' -Characters $UppercaseCharacters -CharacterClass Uppercase
        $nonDigitCharacterSets.Add($UppercaseCharacters)
    }
    if ($IncludeSpecialCharacters) {
        Assert-ADUserPasswordCharacterSet -Name 'спецсимволы' -Characters $SpecialCharacters -CharacterClass Special
        $nonDigitCharacterSets.Add($SpecialCharacters)
    }
    $nonDigitCharacters = $nonDigitCharacterSets -join ''
    $requiredNonDigitCount = $nonDigitCharacterSets.Count
    $effectiveDigitCharacters = ''
    if ($IncludeDigits) {
        Assert-ADUserPasswordCharacterSet -Name 'цифры' -Characters $DigitCharacters -CharacterClass Digits
        $allowedDigitCharacters = '0123456789'.Substring($MinimumDigitValue, $MaximumDigitValue - $MinimumDigitValue + 1)
        $filteredDigitCharacters = [System.Collections.Generic.List[char]]::new()
        foreach ($digitCharacter in $DigitCharacters.ToCharArray()) {
            if ($allowedDigitCharacters.Contains([string]$digitCharacter)) {
                $filteredDigitCharacters.Add($digitCharacter)
            }
        }
        if ($filteredDigitCharacters.Count -eq 0) {
            throw 'Набор цифр не содержит значений из выбранного диапазона.'
        }
        $effectiveDigitCharacters = -join $filteredDigitCharacters
    }

    if ($IncludeDigits) {
        if ($requiredNonDigitCount -eq 0) {
            if ($MinimumDigitCount -gt $Length -or $MaximumDigitCount -lt $Length) {
                throw 'Если выбраны только цифры, диапазон их количества должен включать всю длину пароля.'
            }
            $effectiveMinimumDigitCount = $Length
            $effectiveMaximumDigitCount = $Length
        }
        else {
            $effectiveMinimumDigitCount = $MinimumDigitCount
            $effectiveMaximumDigitCount = [Math]::Min($MaximumDigitCount, $Length - $requiredNonDigitCount)
            if ($MinimumDigitCount -gt $effectiveMaximumDigitCount) {
                throw 'Длина пароля недостаточна для выбранного количества цифр и остальных включенных типов символов.'
            }
        }
    }

    $randomSource = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $passwordCharacters = [System.Collections.Generic.List[char]]::new()
        $digitCount = 0

        foreach ($characterSet in $nonDigitCharacterSets) {
            $index = Get-ADUserRandomIndex -RandomSource $randomSource -Maximum $characterSet.Length
            $passwordCharacters.Add($characterSet[$index])
        }
        $nonDigitCount = $nonDigitCharacterSets.Count

        if ($IncludeDigits) {
            $digitCount = $effectiveMinimumDigitCount + (Get-ADUserRandomIndex `
                    -RandomSource $randomSource `
                    -Maximum ($effectiveMaximumDigitCount - $effectiveMinimumDigitCount + 1))
            for ($index = 0; $index -lt $digitCount; $index++) {
                $characterIndex = Get-ADUserRandomIndex -RandomSource $randomSource -Maximum $effectiveDigitCharacters.Length
                $passwordCharacters.Add($effectiveDigitCharacters[$characterIndex])
            }
        }

        while ($passwordCharacters.Count -lt $Length) {
            if ($nonDigitCharacters.Length -eq 0 -or $nonDigitCount -ge ($Length - $digitCount)) {
                throw 'Не удалось сформировать пароль с указанными настройками.'
            }
            $index = Get-ADUserRandomIndex -RandomSource $randomSource -Maximum $nonDigitCharacters.Length
            $passwordCharacters.Add($nonDigitCharacters[$index])
            $nonDigitCount++
        }

        for ($index = $passwordCharacters.Count - 1; $index -gt 0; $index--) {
            $swapIndex = Get-ADUserRandomIndex -RandomSource $randomSource -Maximum ($index + 1)
            $character = $passwordCharacters[$index]
            $passwordCharacters[$index] = $passwordCharacters[$swapIndex]
            $passwordCharacters[$swapIndex] = $character
        }

        return -join $passwordCharacters
    }
    finally {
        $randomSource.Dispose()
    }
}

function ConvertTo-ADUserResultCsvLines {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$FullName,
        [Parameter(Mandatory)]
        [string]$SamAccountName,
        [Parameter(Mandatory)]
        [string]$Password
    )

    $record = [pscustomobject][ordered]@{
        'ФИО'     = $FullName
        ADLogin   = $SamAccountName
        PASSWORD  = $Password
    }
    return @($record | ConvertTo-Csv -NoTypeInformation)
}

function Set-ADUserCreationFileAcl {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$Path
    )

    if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
        throw 'Ограничение ACL для файла результата поддерживается только в Windows.'
    }

    $acl = Get-Acl -LiteralPath $Path -ErrorAction Stop
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($existingRule in @($acl.Access)) {
        [void]$acl.RemoveAccessRuleSpecific($existingRule)
    }

    $principals = @(
        [System.Security.Principal.WindowsIdentity]::GetCurrent().User
        [System.Security.Principal.SecurityIdentifier]::new('S-1-5-18')
        [System.Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
    )
    foreach ($principal in $principals) {
        $rule = [System.Security.AccessControl.FileSystemAccessRule]::new(
            $principal,
            [System.Security.AccessControl.FileSystemRights]::FullControl,
            [System.Security.AccessControl.AccessControlType]::Allow
        )
        [void]$acl.AddAccessRule($rule)
    }

    Set-Acl -LiteralPath $Path -AclObject $acl -ErrorAction Stop
}

function Add-ADUserCreationResult {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [string]$FullName,
        [Parameter(Mandatory)]
        [string]$SamAccountName,
        [Parameter(Mandatory)]
        [string]$Password
    )

    $csvLines = @(ConvertTo-ADUserResultCsvLines -FullName $FullName -SamAccountName $SamAccountName -Password $Password)
    $fileExists = Test-Path -LiteralPath $Path -PathType Leaf
    if (-not $fileExists) {
        $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        $stream.Dispose()
    }

    Set-ADUserCreationFileAcl -Path $Path
    if (-not $fileExists -or (Get-Item -LiteralPath $Path).Length -eq 0) {
        [System.IO.File]::WriteAllLines($Path, $csvLines, [System.Text.UTF8Encoding]::new($true))
        return
    }

    $existingContent = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    $existingHeader = ($existingContent -split "\r?\n", 2)[0].TrimEnd([char]0xFEFF)
    if ($existingHeader -ne $csvLines[0]) {
        throw "Файл результата '$Path' уже существует, но его заголовок CSV не соответствует ожидаемому."
    }

    $separator = if ($existingContent.EndsWith("`n") -or $existingContent.EndsWith("`r")) { '' } else { [Environment]::NewLine }
    [System.IO.File]::AppendAllText(
        $Path,
        $separator + $csvLines[1] + [Environment]::NewLine,
        [System.Text.UTF8Encoding]::new($false)
    )
}
