#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
    throw 'Графический сценарий создания пользователя доступен только в Windows.'
}

. (Join-Path $PSScriptRoot 'New-ADUser.Helpers.ps1')

if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
    throw 'Модуль ActiveDirectory недоступен. Установите RSAT-AD-PowerShell.'
}
Import-Module ActiveDirectory -ErrorAction Stop

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

function New-ADUserLabel {
    param (
        [string]$Text,
        [int]$X,
        [int]$Y,
        [int]$Width = 160
    )

    $label = [System.Windows.Forms.Label]::new()
    $label.Text = $Text
    $label.Location = [System.Drawing.Point]::new($X, $Y)
    $label.Size = [System.Drawing.Size]::new($Width, 25)
    $label.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    return $label
}

function Show-ADUserMessage {
    param (
        [string]$Message,
        [string]$Title,
        [System.Windows.Forms.MessageBoxIcon]$Icon
    )

    [void][System.Windows.Forms.MessageBox]::Show(
        $form,
        $Message,
        $Title,
        [System.Windows.Forms.MessageBoxButtons]::OK,
        $Icon
    )
}

$form = [System.Windows.Forms.Form]::new()
$form.Text = 'Создание пользователя Active Directory'
$form.StartPosition = 'CenterScreen'
$form.Size = [System.Drawing.Size]::new(660, 760)
$form.MinimumSize = [System.Drawing.Size]::new(660, 760)
$form.Font = [System.Drawing.Font]::new('Segoe UI', 9)

$fieldDefinitions = @(
    @{ Key = 'LastName'; Label = 'Фамилия:' }
    @{ Key = 'FirstName'; Label = 'Имя:' }
    @{ Key = 'MiddleName'; Label = 'Отчество:' }
    @{ Key = 'Email'; Label = 'E-mail (@ckbm.ru):' }
    @{ Key = 'JobTitle'; Label = 'Должность:' }
    @{ Key = 'Department'; Label = 'Отдел:' }
    @{ Key = 'EmployeeID'; Label = 'Табельный номер:' }
)
$inputBoxes = @{}
$rowY = 18
foreach ($field in $fieldDefinitions) {
    $form.Controls.Add((New-ADUserLabel -Text $field.Label -X 18 -Y $rowY -Width 180))
    $textBox = [System.Windows.Forms.TextBox]::new()
    $textBox.Location = [System.Drawing.Point]::new(205, $rowY)
    $textBox.Size = [System.Drawing.Size]::new(420, 26)
    $textBox.Anchor = 'Top, Left, Right'
    $form.Controls.Add($textBox)
    $inputBoxes[$field.Key] = $textBox
    $rowY += 42
}

$passwordOptions = [System.Windows.Forms.GroupBox]::new()
$passwordOptions.Text = 'Настройки пароля'
$passwordOptions.Location = [System.Drawing.Point]::new(18, 310)
$passwordOptions.Size = [System.Drawing.Size]::new(610, 200)
$form.Controls.Add($passwordOptions)

$passwordOptionsCheckBoxes = @{}
$passwordCheckBoxDefinitions = @(
    @{ Key = 'IncludeSpecialCharacters'; Text = 'Спецсимволы'; X = 18; Width = 125 }
    @{ Key = 'IncludeUppercase'; Text = 'Заглавные'; X = 155; Width = 115 }
    @{ Key = 'IncludeLowercase'; Text = 'Строчные'; X = 285; Width = 105 }
    @{ Key = 'IncludeDigits'; Text = 'Цифры'; X = 405; Width = 100 }
)
foreach ($definition in $passwordCheckBoxDefinitions) {
    $checkBox = [System.Windows.Forms.CheckBox]::new()
    $checkBox.Text = $definition.Text
    $checkBox.Location = [System.Drawing.Point]::new($definition.X, 25)
    $checkBox.Size = [System.Drawing.Size]::new($definition.Width, 24)
    $checkBox.Checked = $true
    $passwordOptions.Controls.Add($checkBox)
    $passwordOptionsCheckBoxes[$definition.Key] = $checkBox
}

$passwordOptions.Controls.Add((New-ADUserLabel -Text 'Длина пароля:' -X 18 -Y 54 -Width 130))
$passwordLengthInput = [System.Windows.Forms.NumericUpDown]::new()
$passwordLengthInput.Location = [System.Drawing.Point]::new(155, 55)
$passwordLengthInput.Size = [System.Drawing.Size]::new(75, 26)
$passwordLengthInput.Minimum = 15
$passwordLengthInput.Maximum = 256
$passwordLengthInput.Value = 15
$passwordOptions.Controls.Add($passwordLengthInput)

$passwordOptions.Controls.Add((New-ADUserLabel -Text 'Диапазон цифр:' -X 244 -Y 54 -Width 105))
$minimumDigitValueInput = [System.Windows.Forms.NumericUpDown]::new()
$minimumDigitValueInput.Location = [System.Drawing.Point]::new(350, 55)
$minimumDigitValueInput.Size = [System.Drawing.Size]::new(45, 26)
$minimumDigitValueInput.Minimum = 0
$minimumDigitValueInput.Maximum = 9
$minimumDigitValueInput.Value = 0
$passwordOptions.Controls.Add($minimumDigitValueInput)
$passwordOptions.Controls.Add((New-ADUserLabel -Text '—' -X 399 -Y 54 -Width 20))
$maximumDigitValueInput = [System.Windows.Forms.NumericUpDown]::new()
$maximumDigitValueInput.Location = [System.Drawing.Point]::new(425, 55)
$maximumDigitValueInput.Size = [System.Drawing.Size]::new(45, 26)
$maximumDigitValueInput.Minimum = 0
$maximumDigitValueInput.Maximum = 9
$maximumDigitValueInput.Value = 9
$passwordOptions.Controls.Add($maximumDigitValueInput)

$passwordOptions.Controls.Add((New-ADUserLabel -Text 'Количество цифр:' -X 18 -Y 84 -Width 180))
$minimumDigitCountInput = [System.Windows.Forms.NumericUpDown]::new()
$minimumDigitCountInput.Location = [System.Drawing.Point]::new(205, 85)
$minimumDigitCountInput.Size = [System.Drawing.Size]::new(55, 26)
$minimumDigitCountInput.Minimum = 1
$minimumDigitCountInput.Maximum = 256
$minimumDigitCountInput.Value = 1
$passwordOptions.Controls.Add($minimumDigitCountInput)
$passwordOptions.Controls.Add((New-ADUserLabel -Text '—' -X 267 -Y 84 -Width 20))
$maximumDigitCountInput = [System.Windows.Forms.NumericUpDown]::new()
$maximumDigitCountInput.Location = [System.Drawing.Point]::new(290, 85)
$maximumDigitCountInput.Size = [System.Drawing.Size]::new(55, 26)
$maximumDigitCountInput.Minimum = 1
$maximumDigitCountInput.Maximum = 256
$maximumDigitCountInput.Value = 12
$passwordOptions.Controls.Add($maximumDigitCountInput)

$passwordCharacterSetInputs = @{}
$passwordCharacterSetDefinitions = @(
    @{ Key = 'IncludeLowercase'; Label = 'Строчные:'; Characters = 'abcdefghijklmnopqrstuvwxyz'; LabelX = 18; InputX = 98; Y = 116; Width = 180 }
    @{ Key = 'IncludeUppercase'; Label = 'Заглавные:'; Characters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'; LabelX = 294; InputX = 386; Y = 116; Width = 204 }
    @{ Key = 'IncludeDigits'; Label = 'Цифры:'; Characters = '0123456789'; LabelX = 18; InputX = 98; Y = 148; Width = 180 }
    @{ Key = 'IncludeSpecialCharacters'; Label = 'Спецсимволы:'; Characters = '!@#$%^&*()-_=+[]{};:,.?'; LabelX = 294; InputX = 386; Y = 148; Width = 204 }
)
foreach ($definition in $passwordCharacterSetDefinitions) {
    $passwordOptions.Controls.Add((New-ADUserLabel -Text $definition.Label -X $definition.LabelX -Y $definition.Y -Width ($definition.InputX - $definition.LabelX - 6)))
    $characterSetInput = [System.Windows.Forms.TextBox]::new()
    $characterSetInput.Location = [System.Drawing.Point]::new($definition.InputX, ($definition.Y + 1))
    $characterSetInput.Size = [System.Drawing.Size]::new($definition.Width, 26)
    $characterSetInput.MaxLength = 256
    $characterSetInput.Text = $definition.Characters
    $passwordOptions.Controls.Add($characterSetInput)
    $passwordCharacterSetInputs[$definition.Key] = $characterSetInput
}

$updatePasswordOptionAvailability = {
    foreach ($key in $passwordOptionsCheckBoxes.Keys) {
        $categoryEnabled = $passwordOptionsCheckBoxes[$key].Checked
        $passwordCharacterSetInputs[$key].Enabled = $categoryEnabled
        if ($key -eq 'IncludeDigits') {
            $minimumDigitValueInput.Enabled = $categoryEnabled
            $maximumDigitValueInput.Enabled = $categoryEnabled
            $minimumDigitCountInput.Enabled = $categoryEnabled
            $maximumDigitCountInput.Enabled = $categoryEnabled
        }
    }

    $maximumDigitCountInput.Maximum = $passwordLengthInput.Value
    if ($maximumDigitCountInput.Value -gt $maximumDigitCountInput.Maximum) {
        $maximumDigitCountInput.Value = $maximumDigitCountInput.Maximum
    }
    $minimumDigitCountInput.Maximum = $maximumDigitCountInput.Value
    if ($minimumDigitCountInput.Value -gt $minimumDigitCountInput.Maximum) {
        $minimumDigitCountInput.Value = $minimumDigitCountInput.Maximum
    }
}
foreach ($checkBox in $passwordOptionsCheckBoxes.Values) {
    $checkBox.Add_CheckedChanged($updatePasswordOptionAvailability)
}
$passwordLengthInput.Add_ValueChanged($updatePasswordOptionAvailability)
$maximumDigitCountInput.Add_ValueChanged($updatePasswordOptionAvailability)
$updatePasswordOptionAvailability.Invoke()

$destinationLabel = New-ADUserLabel -Text 'Организация: ЦКБМ; тип: Основные; группа: role_Domain_User' -X 18 -Y 520 -Width 610
$destinationLabel.Size = [System.Drawing.Size]::new(610, 28)
$form.Controls.Add($destinationLabel)
$ouLabel = New-ADUserLabel -Text 'OU=New Object,OU=Domain Object,DC=atom,DC=local' -X 18 -Y 549 -Width 610
$ouLabel.Size = [System.Drawing.Size]::new(610, 28)
$form.Controls.Add($ouLabel)

$createButton = [System.Windows.Forms.Button]::new()
$createButton.Text = 'Создать пользователя'
$createButton.Location = [System.Drawing.Point]::new(205, 590)
$createButton.Size = [System.Drawing.Size]::new(190, 36)
$form.Controls.Add($createButton)

$statusLabel = New-ADUserLabel -Text 'Готово к созданию учетной записи.' -X 18 -Y 640 -Width 610
$statusLabel.Size = [System.Drawing.Size]::new(610, 55)
$statusLabel.Anchor = 'Top, Left, Right'
$form.Controls.Add($statusLabel)

$createButton.Add_Click({
        $createButton.Enabled = $false
        $statusLabel.ForeColor = [System.Drawing.SystemColors]::ControlText
        $statusLabel.Text = 'Проверка данных и создание учетной записи...'
        $form.Refresh()

        try {
            $provisioningData = New-ADUserProvisioningData `
                -LastName $inputBoxes.LastName.Text `
                -FirstName $inputBoxes.FirstName.Text `
                -MiddleName $inputBoxes.MiddleName.Text `
                -Email $inputBoxes.Email.Text `
                -JobTitle $inputBoxes.JobTitle.Text `
                -Department $inputBoxes.Department.Text `
                -EmployeeID $inputBoxes.EmployeeID.Text

            $password = New-ADUserPassword `
                -Length ([int]$passwordLengthInput.Value) `
                -IncludeLowercase $passwordOptionsCheckBoxes.IncludeLowercase.Checked `
                -IncludeUppercase $passwordOptionsCheckBoxes.IncludeUppercase.Checked `
                -IncludeDigits $passwordOptionsCheckBoxes.IncludeDigits.Checked `
                -IncludeSpecialCharacters $passwordOptionsCheckBoxes.IncludeSpecialCharacters.Checked `
                -MinimumDigitValue ([int]$minimumDigitValueInput.Value) `
                -MaximumDigitValue ([int]$maximumDigitValueInput.Value) `
                -LowercaseCharacters $passwordCharacterSetInputs.IncludeLowercase.Text `
                -UppercaseCharacters $passwordCharacterSetInputs.IncludeUppercase.Text `
                -DigitCharacters $passwordCharacterSetInputs.IncludeDigits.Text `
                -SpecialCharacters $passwordCharacterSetInputs.IncludeSpecialCharacters.Text `
                -MinimumDigitCount ([int]$minimumDigitCountInput.Value) `
                -MaximumDigitCount ([int]$maximumDigitCountInput.Value)

            $existingUser = Get-ADUser -Filter "SamAccountName -eq '$($provisioningData.SamAccountName)'" -ErrorAction Stop
            if ($existingUser) {
                throw "Пользователь с логином '$($provisioningData.SamAccountName)' уже существует."
            }

            Get-ADOrganizationalUnit -Identity $provisioningData.Path -ErrorAction Stop | Out-Null
            Get-ADGroup -Identity 'role_Domain_User' -ErrorAction Stop | Out-Null

            $securePassword = ConvertTo-SecureString -String $password -AsPlainText -Force
            try {
                New-ADUser `
                    -Name $provisioningData.FullName `
                    -GivenName $provisioningData.GivenName `
                    -Surname $provisioningData.Surname `
                    -DisplayName $provisioningData.FullName `
                    -SamAccountName $provisioningData.SamAccountName `
                    -UserPrincipalName $provisioningData.UserPrincipalName `
                    -EmailAddress $provisioningData.Email `
                    -Title $provisioningData.Title `
                    -Department $provisioningData.Department `
                    -Company $provisioningData.Company `
                    -EmployeeID $provisioningData.EmployeeID `
                    -OtherAttributes @{ employeeType = $provisioningData.EmployeeType } `
                    -Path $provisioningData.Path `
                    -AccountPassword $securePassword `
                    -Enabled $true `
                    -ChangePasswordAtLogon $true `
                    -ErrorAction Stop
            }
            finally {
                $securePassword.Dispose()
            }

            $groupError = $null
            try {
                Add-ADGroupMember -Identity 'role_Domain_User' -Members $provisioningData.SamAccountName -ErrorAction Stop
            }
            catch {
                $groupError = $_.Exception.Message
            }

            $resultPath = Join-Path $PSScriptRoot 'AD-Create.csv'
            try {
                Add-ADUserCreationResult `
                    -Path $resultPath `
                    -FullName $provisioningData.FullName `
                    -SamAccountName $provisioningData.SamAccountName `
                    -Password $password
            }
            catch {
                $resultError = $_.Exception.Message
                $failureDetails = @(
                    "Пользователь '$($provisioningData.SamAccountName)' создан, но не удалось записать CSV: $resultError"
                )
                if ($groupError) {
                    $failureDetails += "Добавить пользователя в role_Domain_User также не удалось: $groupError"
                }
                $failureDetails += "Пароль для восстановления вручную: $password"
                $statusLabel.Text = 'Учетная запись создана, но результат не сохранен.'
                $statusLabel.ForeColor = [System.Drawing.Color]::DarkRed
                Show-ADUserMessage `
                    -Message ($failureDetails -join "`r`n`r`n") `
                    -Title 'Ошибка сохранения результата' `
                    -Icon ([System.Windows.Forms.MessageBoxIcon]::Error)
                return
            }

            if ($groupError) {
                $statusLabel.Text = 'Учетная запись создана, но не добавлена в группу.'
                $statusLabel.ForeColor = [System.Drawing.Color]::DarkRed
                Show-ADUserMessage `
                    -Message "Пользователь '$($provisioningData.SamAccountName)' создан и записан в '$resultPath', но добавить его в role_Domain_User не удалось: $groupError" `
                    -Title 'Не удалось добавить в группу' `
                    -Icon ([System.Windows.Forms.MessageBoxIcon]::Error)
                return
            }

            $statusLabel.Text = "Пользователь $($provisioningData.SamAccountName) создан и добавлен в группу."
            $statusLabel.ForeColor = [System.Drawing.Color]::DarkGreen
            Show-ADUserMessage `
                -Message "Пользователь '$($provisioningData.SamAccountName)' создан, добавлен в role_Domain_User и записан в:`r`n$resultPath`r`n`r`nДоступ к CSV ограничен текущей учетной записью, администраторами и SYSTEM." `
                -Title 'Пользователь создан' `
                -Icon ([System.Windows.Forms.MessageBoxIcon]::Information)
        }
        catch {
            $statusLabel.Text = 'Не удалось создать пользователя.'
            $statusLabel.ForeColor = [System.Drawing.Color]::DarkRed
            Show-ADUserMessage `
                -Message $_.Exception.Message `
                -Title 'Ошибка создания пользователя' `
                -Icon ([System.Windows.Forms.MessageBoxIcon]::Error)
        }
        finally {
            $createButton.Enabled = $true
        }
    })

[void]$form.ShowDialog()
