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

function New-ADUserPassword {
    [CmdletBinding()]
    param ()

    $randomSource = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $characterSets = @(
            'abcdefghijklmnopqrstuvwxyz'
            'ABCDEFGHIJKLMNOPQRSTUVWXYZ'
            '0123456789'
            '!@#$%^&*()-_=+[]{};:,.?'
        )
        $allCharacters = $characterSets -join ''
        $passwordCharacters = [System.Collections.Generic.List[char]]::new()

        foreach ($characterSet in $characterSets) {
            $index = Get-ADUserRandomIndex -RandomSource $randomSource -Maximum $characterSet.Length
            $passwordCharacters.Add($characterSet[$index])
        }

        while ($passwordCharacters.Count -lt 15) {
            $index = Get-ADUserRandomIndex -RandomSource $randomSource -Maximum $allCharacters.Length
            $passwordCharacters.Add($allCharacters[$index])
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
