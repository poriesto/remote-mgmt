#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
    throw 'Графический просмотр журнала доступен только в Windows.'
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Import-Module (Join-Path $PSScriptRoot 'remotemgmt.psm1') -Force
[System.Windows.Forms.Application]::EnableVisualStyles()

function New-LogLabel {
    param (
        [string]$Text,
        [int]$X,
        [int]$Y,
        [int]$Width = 100
    )

    $label = [System.Windows.Forms.Label]::new()
    $label.Text = $Text
    $label.Location = [System.Drawing.Point]::new($X, $Y)
    $label.Size = [System.Drawing.Size]::new($Width, 24)
    $label.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    return $label
}

$form = [System.Windows.Forms.Form]::new()
$form.Text = 'Журнал операций remote-mgmt'
$form.StartPosition = 'CenterScreen'
$form.Size = [System.Drawing.Size]::new(1240, 760)
$form.MinimumSize = [System.Drawing.Size]::new(900, 600)
$form.Font = [System.Drawing.Font]::new('Segoe UI', 9)

$form.Controls.Add((New-LogLabel 'Файл журнала:' 12 14 100))
$pathBox = [System.Windows.Forms.TextBox]::new()
$pathBox.Location = [System.Drawing.Point]::new(112, 14)
$pathBox.Size = [System.Drawing.Size]::new(930, 26)
$pathBox.Anchor = 'Top, Left, Right'
$pathBox.Text = $env:REMOTEMGMT_LOG_PATH
if ([string]::IsNullOrWhiteSpace($pathBox.Text)) {
    $logRoot = $env:ProgramData
    if ([string]::IsNullOrWhiteSpace($logRoot)) {
        $logRoot = [Environment]::GetFolderPath('LocalApplicationData')
    }
    if ([string]::IsNullOrWhiteSpace($logRoot)) {
        $logRoot = $HOME
    }
    $pathBox.Text = Join-Path (Join-Path $logRoot 'RemoteMgmt') 'remote-mgmt.jsonl'
}
$form.Controls.Add($pathBox)

$browseButton = [System.Windows.Forms.Button]::new()
$browseButton.Text = 'Обзор...'
$browseButton.Location = [System.Drawing.Point]::new(1050, 12)
$browseButton.Size = [System.Drawing.Size]::new(85, 30)
$browseButton.Anchor = 'Top, Right'
$form.Controls.Add($browseButton)

$refreshButton = [System.Windows.Forms.Button]::new()
$refreshButton.Text = 'Обновить'
$refreshButton.Location = [System.Drawing.Point]::new(1145, 12)
$refreshButton.Size = [System.Drawing.Size]::new(80, 30)
$refreshButton.Anchor = 'Top, Right'
$form.Controls.Add($refreshButton)

$form.Controls.Add((New-LogLabel 'С даты:' 12 53 60))
$fromPicker = [System.Windows.Forms.DateTimePicker]::new()
$fromPicker.Format = 'Custom'
$fromPicker.CustomFormat = 'yyyy-MM-dd HH:mm:ss'
$fromPicker.ShowCheckBox = $true
$fromPicker.Checked = $false
$fromPicker.Location = [System.Drawing.Point]::new(72, 53)
$fromPicker.Size = [System.Drawing.Size]::new(190, 26)
$form.Controls.Add($fromPicker)

$form.Controls.Add((New-LogLabel 'По дату:' 275 53 65))
$toPicker = [System.Windows.Forms.DateTimePicker]::new()
$toPicker.Format = 'Custom'
$toPicker.CustomFormat = 'yyyy-MM-dd HH:mm:ss'
$toPicker.ShowCheckBox = $true
$toPicker.Checked = $false
$toPicker.Location = [System.Drawing.Point]::new(340, 53)
$toPicker.Size = [System.Drawing.Size]::new(190, 26)
$form.Controls.Add($toPicker)

$form.Controls.Add((New-LogLabel 'Статус:' 545 53 60))
$statusBox = [System.Windows.Forms.ComboBox]::new()
$statusBox.DropDownStyle = 'DropDownList'
[void]$statusBox.Items.AddRange(@('Все', 'Started', 'Succeeded', 'Failed', 'Skipped'))
$statusBox.SelectedIndex = 0
$statusBox.Location = [System.Drawing.Point]::new(605, 53)
$statusBox.Size = [System.Drawing.Size]::new(125, 26)
$form.Controls.Add($statusBox)

$form.Controls.Add((New-LogLabel 'Действие:' 745 53 70))
$functionBox = [System.Windows.Forms.TextBox]::new()
$functionBox.Location = [System.Drawing.Point]::new(815, 53)
$functionBox.Size = [System.Drawing.Size]::new(150, 26)
$form.Controls.Add($functionBox)

$form.Controls.Add((New-LogLabel 'Компьютер:' 12 91 80))
$computerBox = [System.Windows.Forms.TextBox]::new()
$computerBox.Location = [System.Drawing.Point]::new(92, 91)
$computerBox.Size = [System.Drawing.Size]::new(180, 26)
$form.Controls.Add($computerBox)

$form.Controls.Add((New-LogLabel 'Учетная запись:' 290 91 105))
$accountBox = [System.Windows.Forms.TextBox]::new()
$accountBox.Location = [System.Drawing.Point]::new(395, 91)
$accountBox.Size = [System.Drawing.Size]::new(220, 26)
$form.Controls.Add($accountBox)

$countLabel = New-LogLabel 'Записей: 0' 635 91 300
$countLabel.Anchor = 'Top, Left, Right'
$form.Controls.Add($countLabel)

$grid = [System.Windows.Forms.DataGridView]::new()
$grid.Location = [System.Drawing.Point]::new(12, 130)
$grid.Size = [System.Drawing.Size]::new(1210, 585)
$grid.Anchor = 'Top, Bottom, Left, Right'
$grid.ReadOnly = $true
$grid.AllowUserToAddRows = $false
$grid.AllowUserToDeleteRows = $false
$grid.AllowUserToOrderColumns = $true
$grid.SelectionMode = 'FullRowSelect'
$grid.MultiSelect = $false
$grid.AutoSizeColumnsMode = 'Fill'
$grid.RowHeadersVisible = $false
[void]$grid.Columns.Add('Timestamp', 'Время')
[void]$grid.Columns.Add('Account', 'Учетная запись')
[void]$grid.Columns.Add('Function', 'Действие')
[void]$grid.Columns.Add('ComputerName', 'Компьютер')
[void]$grid.Columns.Add('Status', 'Статус')
[void]$grid.Columns.Add('Message', 'Результат')
[void]$grid.Columns.Add('OperationId', 'ID операции')
$grid.Columns['Timestamp'].FillWeight = 120
$grid.Columns['Account'].FillWeight = 110
$grid.Columns['Function'].FillWeight = 105
$grid.Columns['ComputerName'].FillWeight = 90
$grid.Columns['Status'].FillWeight = 75
$grid.Columns['Message'].FillWeight = 200
$grid.Columns['OperationId'].FillWeight = 120
$form.Controls.Add($grid)

$fileDialog = [System.Windows.Forms.OpenFileDialog]::new()
$fileDialog.Filter = 'Журналы JSON Lines (*.jsonl)|*.jsonl|Все файлы (*.*)|*.*'
$fileDialog.Title = 'Выберите журнал операций'
$fileDialog.CheckFileExists = $true

$browseButton.Add_Click({
        if ($fileDialog.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK) {
            $pathBox.Text = $fileDialog.FileName
        }
    })

$refreshButton.Add_Click({
        $readParameters = @{ LogPath = $pathBox.Text.Trim() }
        if ($fromPicker.Checked) {
            $readParameters.From = [DateTimeOffset]$fromPicker.Value
        }
        if ($toPicker.Checked) {
            $readParameters.To = [DateTimeOffset]$toPicker.Value
        }
        if ($statusBox.SelectedIndex -gt 0) {
            $readParameters.Status = $statusBox.SelectedItem
        }
        if (-not [string]::IsNullOrWhiteSpace($functionBox.Text)) {
            $readParameters.FunctionName = $functionBox.Text.Trim()
        }
        if (-not [string]::IsNullOrWhiteSpace($computerBox.Text)) {
            $readParameters.ComputerName = $computerBox.Text.Trim()
        }
        if (-not [string]::IsNullOrWhiteSpace($accountBox.Text)) {
            $readParameters.Account = $accountBox.Text.Trim()
        }

        try {
            $entries = @(Get-RemoteMgmtLog @readParameters)
            $grid.Rows.Clear()
            foreach ($entry in $entries) {
                $timestamp = if ($entry.PSObject.Properties['Timestamp'] -and $entry.Timestamp) {
                    $entry.Timestamp
                }
                else {
                    $entry.TimestampUtc
                }
                $localTimestamp = [DateTimeOffset]::Parse([string]$timestamp).ToLocalTime()
                $displayTimestamp = $localTimestamp.ToString('yyyy-MM-dd HH:mm:ss zzz')
                $account = if ($entry.PSObject.Properties['Account'] -and $entry.Account) { $entry.Account } else { '-' }
                [void]$grid.Rows.Add(
                    $displayTimestamp,
                    $account,
                    $entry.Function,
                    $entry.ComputerName,
                    $entry.Status,
                    $entry.Message,
                    $entry.OperationId
                )
            }
            $countLabel.Text = "Записей: $($entries.Count)"
        }
        catch {
            $countLabel.Text = "Ошибка чтения журнала: $($_.Exception.Message)"
            [System.Windows.Forms.MessageBox]::Show(
                $form,
                $_.Exception.Message,
                'Не удалось прочитать журнал',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error
            ) | Out-Null
        }
    })

$refreshButton.PerformClick()
[void]$form.ShowDialog()
