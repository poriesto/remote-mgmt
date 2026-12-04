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
$form.Size = [System.Drawing.Size]::new(660, 540)
$form.MinimumSize = [System.Drawing.Size]::new(660, 540)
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

$destinationLabel = New-ADUserLabel -Text 'Организация: ЦКБМ; тип: Основные; группа: role_Domain_User' -X 18 -Y 316 -Width 610
$destinationLabel.Size = [System.Drawing.Size]::new(610, 28)
$form.Controls.Add($destinationLabel)
$ouLabel = New-ADUserLabel -Text 'OU=New Object,OU=Domain Object,DC=atom,DC=local' -X 18 -Y 345 -Width 610
$ouLabel.Size = [System.Drawing.Size]::new(610, 28)
$form.Controls.Add($ouLabel)

$createButton = [System.Windows.Forms.Button]::new()
$createButton.Text = 'Создать пользователя'
$createButton.Location = [System.Drawing.Point]::new(205, 390)
$createButton.Size = [System.Drawing.Size]::new(190, 36)
$form.Controls.Add($createButton)

$statusLabel = New-ADUserLabel -Text 'Готово к созданию учетной записи.' -X 18 -Y 440 -Width 610
$statusLabel.Size = [System.Drawing.Size]::new(610, 40)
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

            $existingUser = Get-ADUser -Filter "SamAccountName -eq '$($provisioningData.SamAccountName)'" -ErrorAction Stop
            if ($existingUser) {
                throw "Пользователь с логином '$($provisioningData.SamAccountName)' уже существует."
            }

            Get-ADOrganizationalUnit -Identity $provisioningData.Path -ErrorAction Stop | Out-Null
            Get-ADGroup -Identity 'role_Domain_User' -ErrorAction Stop | Out-Null

            $password = New-ADUserPassword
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
