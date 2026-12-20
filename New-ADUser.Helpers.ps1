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
        Path             = 'OU=New Object,OU=Domain Objects,DC=atom,DC=local'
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

function New-ADUserPassword {
    [CmdletBinding()]
    param (
        [ValidateRange(15, 256)]
        [int]$Length = 15,
        [bool]$IncludeLowercase = $true,
        [string]$LowercasePool = 'abcdefghijklmnopqrstuvwxyz',
        [bool]$IncludeUppercase = $true,
        [string]$UppercasePool = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
        [bool]$IncludeDigits = $true,
        [string]$DigitsPool = '0123456789',
        [bool]$IncludeSpecialCharacters = $true,
        [string]$SpecialCharactersPool = '!@#$%^&*()-_=+[]{};:,.?',
        [ValidateRange(0, 9)]
        [int]$MinimumDigitValue = 0,
        [ValidateRange(0, 9)]
        [int]$MaximumDigitValue = 9,
        [ValidateRange(0, 256)]
        [int]$MinimumDigitCount = 1,
        [ValidateRange(0, 256)]
        [int]$MaximumDigitCount = 15
    )

    if (-not ($IncludeLowercase -or $IncludeUppercase -or $IncludeDigits -or $IncludeSpecialCharacters)) {
        throw 'Выберите хотя бы один тип символов для пароля.'
    }

    $characterPoolDefinitions = @(
        @{
            Enabled = $IncludeLowercase
            Name    = 'строчных букв'
            Value   = $LowercasePool
            Pattern = '\A[a-z]+\z'
            Error   = 'должен содержать только строчные латинские буквы'
        }
        @{
            Enabled = $IncludeUppercase
            Name    = 'заглавных букв'
            Value   = $UppercasePool
            Pattern = '\A[A-Z]+\z'
            Error   = 'должен содержать только заглавные латинские буквы'
        }
        @{
            Enabled = $IncludeDigits
            Name    = 'цифр'
            Value   = $DigitsPool
            Pattern = '\A[0-9]+\z'
            Error   = 'должен содержать только цифры'
        }
        @{
            Enabled = $IncludeSpecialCharacters
            Name    = 'спецсимволов'
            Value   = $SpecialCharactersPool
            Pattern = '\A[\x21-\x2F\x3A-\x40\x5B-\x60\x7B-\x7E]+\z'
            Error   = 'должен содержать только печатные спецсимволы без букв, цифр и пробелов'
        }
    )
    foreach ($poolDefinition in $characterPoolDefinitions) {
        if (-not $poolDefinition.Enabled) {
            continue
        }
        if ([string]::IsNullOrEmpty($poolDefinition.Value)) {
            throw "Пул $($poolDefinition.Name) не может быть пустым."
        }
        if ($poolDefinition.Value.Length -gt 256) {
            throw "Пул $($poolDefinition.Name) не может содержать более 256 символов."
        }
        if ($poolDefinition.Value -cnotmatch $poolDefinition.Pattern) {
            throw "Пул $($poolDefinition.Name) $($poolDefinition.Error)."
        }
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
        $nonDigitCharacterSets.Add($LowercasePool)
    }
    if ($IncludeUppercase) {
        $nonDigitCharacterSets.Add($UppercasePool)
    }
    if ($IncludeSpecialCharacters) {
        $nonDigitCharacterSets.Add($SpecialCharactersPool)
    }
    $nonDigitCharacters = $nonDigitCharacterSets -join ''
    $requiredNonDigitCount = $nonDigitCharacterSets.Count
    $digitCharacters = if ($IncludeDigits) {
        $allowedDigitValues = '0123456789'.Substring($MinimumDigitValue, $MaximumDigitValue - $MinimumDigitValue + 1)
        $selectedDigits = [System.Text.StringBuilder]::new()
        foreach ($digit in $DigitsPool.ToCharArray()) {
            if ($allowedDigitValues.Contains([string]$digit)) {
                [void]$selectedDigits.Append($digit)
            }
        }
        if ($selectedDigits.Length -eq 0) {
            throw 'Пул цифр не содержит значений из выбранного диапазона.'
        }
        $selectedDigits.ToString()
    }
    else {
        ''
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
                $characterIndex = Get-ADUserRandomIndex -RandomSource $randomSource -Maximum $digitCharacters.Length
                $passwordCharacters.Add($digitCharacters[$characterIndex])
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

function Get-ADUSerGroups{
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$SamAccountName
    )

    try {
        $user = Get-ADUser -Identity $SamAccountName -Properties MemberOf -ErrorAction Stop
        $groups = $user.MemberOf | ForEach-Object { (Get-ADGroup -Identity $_).Name }
        return $groups
    }
    catch {
        Write-Warning "Не удалось получить группы для пользователя '$SamAccountName': $_"
        return @()
    }
}

function Get-UserComputer {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$SamAccountName
    )

    try {
        $computer = Get-ADComputer -Properties Name -Filter {Description -like "*$SamAccountName*" } -ErrorAction Stop
        return $computer
    }
    catch {
        Write-Warning "Не удалось получить компьютер для пользователя '$SamAccountName': $_"
        return $null
    }
}