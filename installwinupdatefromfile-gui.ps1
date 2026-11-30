#Requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
    throw 'Графический интерфейс доступен только в Windows.'
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

[System.Windows.Forms.Application]::EnableVisualStyles()

$script:UpdateScriptPath = Join-Path $PSScriptRoot 'installwinupdatefromfile.ps1'
$script:ActiveProcess = $null
$script:OutputQueue = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()

function New-Label {
    param (
        [string]$Text,
        [int]$X,
        [int]$Y,
        [int]$Width = 160
    )

    $label = [System.Windows.Forms.Label]::new()
    $label.Text = $Text
    $label.Location = [System.Drawing.Point]::new($X, $Y)
    $label.Size = [System.Drawing.Size]::new($Width, 24)
    $label.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    return $label
}

function ConvertTo-NativeArgument {
    param (
        [Parameter(Mandatory)]
        [string]$Value
    )

    '"' + ($Value -replace '"', '\"') + '"'
}

$form = [System.Windows.Forms.Form]::new()
$form.Text = 'Установка обновлений Windows из файла'
$form.StartPosition = 'CenterScreen'
$form.Size = [System.Drawing.Size]::new(820, 690)
$form.MinimumSize = [System.Drawing.Size]::new(820, 690)
$form.Font = [System.Drawing.Font]::new('Segoe UI', 9)

$form.Controls.Add((New-Label 'MSU-файл или папка обновлений:' 16 18 215))
$updatePathBox = [System.Windows.Forms.TextBox]::new()
$updatePathBox.Location = [System.Drawing.Point]::new(235, 18)
$updatePathBox.Size = [System.Drawing.Size]::new(300, 26)
$updatePathBox.Anchor = 'Top, Left, Right'
$form.Controls.Add($updatePathBox)

$browseFolderButton = [System.Windows.Forms.Button]::new()
$browseFolderButton.Text = 'Папка...'
$browseFolderButton.Location = [System.Drawing.Point]::new(545, 16)
$browseFolderButton.Size = [System.Drawing.Size]::new(120, 30)
$browseFolderButton.Anchor = 'Top, Right'
$form.Controls.Add($browseFolderButton)

$browseFileButton = [System.Windows.Forms.Button]::new()
$browseFileButton.Text = 'Файл...'
$browseFileButton.Location = [System.Drawing.Point]::new(665, 16)
$browseFileButton.Size = [System.Drawing.Size]::new(120, 30)
$browseFileButton.Anchor = 'Top, Right'
$form.Controls.Add($browseFileButton)

$form.Controls.Add((New-Label 'Источник компьютеров:' 16 61 215))
$sourceBox = [System.Windows.Forms.ComboBox]::new()
$sourceBox.DropDownStyle = 'DropDownList'
$sourceBox.Items.AddRange(@(
        'Файл со списком компьютеров'
        'Группа Active Directory'
        'Все компьютеры домена'
    ))
$sourceBox.SelectedIndex = 0
$sourceBox.Location = [System.Drawing.Point]::new(235, 59)
$sourceBox.Size = [System.Drawing.Size]::new(420, 28)
$sourceBox.Anchor = 'Top, Left, Right'
$form.Controls.Add($sourceBox)

$sourceValueLabel = New-Label 'Файл списка:' 16 101 215
$form.Controls.Add($sourceValueLabel)
$sourceValueBox = [System.Windows.Forms.TextBox]::new()
$sourceValueBox.Location = [System.Drawing.Point]::new(235, 99)
$sourceValueBox.Size = [System.Drawing.Size]::new(420, 26)
$sourceValueBox.Anchor = 'Top, Left, Right'
$form.Controls.Add($sourceValueBox)

$browseListButton = [System.Windows.Forms.Button]::new()
$browseListButton.Text = 'Обзор...'
$browseListButton.Location = [System.Drawing.Point]::new(665, 97)
$browseListButton.Size = [System.Drawing.Size]::new(120, 30)
$browseListButton.Anchor = 'Top, Right'
$form.Controls.Add($browseListButton)

$dryRunCheckBox = [System.Windows.Forms.CheckBox]::new()
$dryRunCheckBox.Text = 'Тестовый запуск (DryRun): только проверка, без копирования и установки'
$dryRunCheckBox.Checked = $true
$dryRunCheckBox.Location = [System.Drawing.Point]::new(235, 140)
$dryRunCheckBox.Size = [System.Drawing.Size]::new(550, 28)
$dryRunCheckBox.Anchor = 'Top, Left, Right'
$form.Controls.Add($dryRunCheckBox)

$form.Controls.Add((New-Label 'Таймаут установки, сек.:' 16 177 215))
$timeoutBox = [System.Windows.Forms.NumericUpDown]::new()
$timeoutBox.Minimum = 1
$timeoutBox.Maximum = 86400
$timeoutBox.Value = 1800
$timeoutBox.Location = [System.Drawing.Point]::new(235, 177)
$timeoutBox.Size = [System.Drawing.Size]::new(120, 26)
$form.Controls.Add($timeoutBox)

$workflowLabel = New-Label 'Схема: копирование MSU → expand -f:* → установка CAB через DISM' 16 210 770
$form.Controls.Add($workflowLabel)

$startButton = [System.Windows.Forms.Button]::new()
$startButton.Text = 'Запустить'
$startButton.Location = [System.Drawing.Point]::new(235, 240)
$startButton.Size = [System.Drawing.Size]::new(140, 34)
$form.Controls.Add($startButton)

$statusLabel = New-Label 'Готово' 390 245 390
$statusLabel.Anchor = 'Top, Left, Right'
$form.Controls.Add($statusLabel)

$outputBox = [System.Windows.Forms.TextBox]::new()
$outputBox.Multiline = $true
$outputBox.ReadOnly = $true
$outputBox.ScrollBars = 'Both'
$outputBox.WordWrap = $false
$outputBox.Font = [System.Drawing.Font]::new('Consolas', 9)
$outputBox.Location = [System.Drawing.Point]::new(16, 285)
$outputBox.Size = [System.Drawing.Size]::new(770, 350)
$outputBox.Anchor = 'Top, Bottom, Left, Right'
$form.Controls.Add($outputBox)

$folderDialog = [System.Windows.Forms.FolderBrowserDialog]::new()
$folderDialog.Description = 'Выберите папку с файлами .msu'
$fileDialog = [System.Windows.Forms.OpenFileDialog]::new()
$fileDialog.Filter = 'Файлы обновлений (*.msu)|*.msu|Все файлы (*.*)|*.*'
$fileDialog.Title = 'Выберите файл обновления'
$listDialog = [System.Windows.Forms.OpenFileDialog]::new()
$listDialog.Filter = 'Текстовые файлы (*.txt)|*.txt|Все файлы (*.*)|*.*'
$listDialog.Title = 'Выберите файл со списком компьютеров'

$browseFolderButton.Add_Click({
        if ($folderDialog.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK) {
            $updatePathBox.Text = $folderDialog.SelectedPath
        }
    })

$browseFileButton.Add_Click({
        if ($fileDialog.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK) {
            $updatePathBox.Text = $fileDialog.FileName
        }
    })

$browseListButton.Add_Click({
        if ($listDialog.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK) {
            $sourceValueBox.Text = $listDialog.FileName
        }
    })

$sourceBox.Add_SelectedIndexChanged({
        switch ($sourceBox.SelectedIndex) {
            0 {
                $sourceValueLabel.Text = 'Файл списка:'
                $sourceValueBox.Enabled = $true
                $browseListButton.Enabled = $true
            }
            1 {
                $sourceValueLabel.Text = 'Имя группы AD:'
                $sourceValueBox.Enabled = $true
                $browseListButton.Enabled = $false
            }
            2 {
                $sourceValueLabel.Text = 'Источник не требует параметров.'
                $sourceValueBox.Enabled = $false
                $browseListButton.Enabled = $false
            }
        }
    })

$timer = [System.Windows.Forms.Timer]::new()
$timer.Interval = 200
$timer.Add_Tick({
        $line = ''
        while ($script:OutputQueue.TryDequeue([ref]$line)) {
            $outputBox.AppendText($line + [Environment]::NewLine)
        }

        if ($script:ActiveProcess -and $script:ActiveProcess.HasExited) {
            $script:ActiveProcess.WaitForExit()
            $line = ''
            while ($script:OutputQueue.TryDequeue([ref]$line)) {
                $outputBox.AppendText($line + [Environment]::NewLine)
            }

            $exitCode = $script:ActiveProcess.ExitCode
            $script:ActiveProcess.Dispose()
            $script:ActiveProcess = $null
            $startButton.Enabled = $true
            if ($exitCode -eq 0) {
                $statusLabel.Text = 'Завершено успешно.'
                $statusLabel.ForeColor = [System.Drawing.Color]::DarkGreen
            }
            elseif ($outputBox.Text -match '(?i)0x80070005|Отказано в доступе|AccessDenied') {
                $statusLabel.Text = 'Ошибка доступа: проверьте права учетной записи WinRM.'
                $statusLabel.ForeColor = [System.Drawing.Color]::DarkRed
                [System.Windows.Forms.MessageBox]::Show(
                    $form,
                    'Установка завершилась отказом в доступе (0x80070005). Учетная запись WinRM должна входить в локальную группу Administrators и не быть ограничена настройками WinRM/JEA. Подробности есть в выводе и CSV-отчете.',
                    'Отказано в доступе',
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Error
                ) | Out-Null
            }
            else {
                $statusLabel.Text = "Завершено с ошибками. Код возврата: $exitCode"
                $statusLabel.ForeColor = [System.Drawing.Color]::DarkRed
            }
            $timer.Stop()
        }
    })

$startButton.Add_Click({
        if (-not (Test-Path -LiteralPath $script:UpdateScriptPath -PathType Leaf)) {
            [System.Windows.Forms.MessageBox]::Show(
                $form,
                "Не найден скрипт установки: $script:UpdateScriptPath",
                'Ошибка',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error
            ) | Out-Null
            return
        }

        $updatePath = $updatePathBox.Text.Trim().Trim('"')
        if (-not $updatePath -or -not (Test-Path -LiteralPath $updatePath)) {
            [System.Windows.Forms.MessageBox]::Show(
                $form,
                'Укажите существующий MSU-файл или папку с обновлениями.',
                'Проверка данных',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Warning
            ) | Out-Null
            return
        }

        if ($sourceBox.SelectedIndex -eq 0) {
            $computerList = $sourceValueBox.Text.Trim().Trim('"')
            if (-not $computerList -or -not (Test-Path -LiteralPath $computerList -PathType Leaf)) {
                [System.Windows.Forms.MessageBox]::Show(
                    $form,
                    'Укажите существующий файл со списком компьютеров.',
                    'Проверка данных',
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Warning
                ) | Out-Null
                return
            }
        }
        elseif ($sourceBox.SelectedIndex -eq 1 -and [string]::IsNullOrWhiteSpace($sourceValueBox.Text)) {
            [System.Windows.Forms.MessageBox]::Show(
                $form,
                'Укажите имя группы Active Directory.',
                'Проверка данных',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Warning
            ) | Out-Null
            return
        }

        $nativeArguments = @(
            '-NoProfile'
            '-ExecutionPolicy'
            'Bypass'
            '-File'
            $script:UpdateScriptPath
            '-UpdateFilePath'
            $updatePath
            '-TimeoutSeconds'
            [string]$timeoutBox.Value
            '-Confirm:$false'
        )

        switch ($sourceBox.SelectedIndex) {
            0 {
                $nativeArguments += @('-ComputerListFile', $sourceValueBox.Text.Trim().Trim('"'))
            }
            1 {
                $nativeArguments += @('-AdGroupName', $sourceValueBox.Text.Trim())
            }
            2 {
                $nativeArguments += '-AllComputers'
            }
        }

        if ($dryRunCheckBox.Checked) {
            $nativeArguments += '-DryRun'
        }

        $powershellPath = Join-Path $PSHOME 'powershell.exe'
        if (-not (Test-Path -LiteralPath $powershellPath -PathType Leaf)) {
            $powershellPath = Join-Path $PSHOME 'pwsh.exe'
        }
        if (-not (Test-Path -LiteralPath $powershellPath -PathType Leaf)) {
            [System.Windows.Forms.MessageBox]::Show(
                $form,
                "Не найден powershell.exe или pwsh.exe в $PSHOME",
                'Ошибка',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error
            ) | Out-Null
            return
        }

        $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $powershellPath
        $startInfo.Arguments = (($nativeArguments | ForEach-Object {
                    ConvertTo-NativeArgument -Value ([string]$_)
                }) -join ' ')
        $startInfo.WorkingDirectory = $PSScriptRoot
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true

        $process = [System.Diagnostics.Process]::new()
        $process.StartInfo = $startInfo
        $process.add_OutputDataReceived({
                if ($EventArgs.Data) {
                    $script:OutputQueue.Enqueue($EventArgs.Data)
                }
            })
        $process.add_ErrorDataReceived({
                if ($EventArgs.Data) {
                    $script:OutputQueue.Enqueue("ОШИБКА: $($EventArgs.Data)")
                }
            })

        try {
            if (-not $process.Start()) {
                throw 'Не удалось запустить процесс PowerShell.'
            }
            $process.BeginOutputReadLine()
            $process.BeginErrorReadLine()
            $script:ActiveProcess = $process
            $startButton.Enabled = $false
            $outputBox.Clear()
            $statusLabel.Text = 'Выполняется...'
            $statusLabel.ForeColor = [System.Drawing.SystemColors]::ControlText
            $timer.Start()
        }
        catch {
            $process.Dispose()
            [System.Windows.Forms.MessageBox]::Show(
                $form,
                "Не удалось запустить установку: $($_.Exception.Message)",
                'Ошибка',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error
            ) | Out-Null
        }
    })

$form.Add_FormClosing({
        if ($script:ActiveProcess -and -not $script:ActiveProcess.HasExited) {
            $_.Cancel = $true
            [System.Windows.Forms.MessageBox]::Show(
                $form,
                'Дождитесь завершения процесса, прежде чем закрыть окно.',
                'Выполнение продолжается',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Information
            ) | Out-Null
        }
    })

[void]$form.ShowDialog()
