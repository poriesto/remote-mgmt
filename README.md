# remote-mgmt

## Описание проекта

`remote-mgmt` — это модуль PowerShell для удалённого управления компьютерами и серверами в доменной инфраструктуре Active Directory. Он предназначен для системных администраторов, которым необходимо выполнять типовые операции на удалённых рабочих станциях и серверах без необходимости заходить на каждую машину вручную.

Модуль позволяет получать сведения о системе, управлять установленными программами и службами, запускать поиск обновлений через WSUS и работать с файлами на отдельных удалённых компьютерах.

## Основные возможности

- удалённая установка и удаление приложений;
- установка MSI-пакетов на удалённый компьютер;
- пакетная установка EXE-пакетов с локального компьютера;
- установка автономных MSU-обновлений с локального компьютера или из доступного ему сетевого хранилища;
- просмотр подходящих под заданные фильтры пакетов обновлений и поиск установленного патча KB;
- запуск и управление службами на удалённых машинах;
- получение сведений о версии Windows и сборке ОС;
- копирование файлов на удалённый компьютер;
- просмотр локальных администраторов и сведений о версии указанного файла;
- запуск программ на удалённой машине;
- вспомогательные функции поиска компьютера по `LastLogonUser` или `Description` (отдельный файл, не часть модуля);
- инициирование поиска обновлений через клиент Windows Update на удалённом компьютере.
- настройка WinRM и удалённого реестра;
- включение и отключение брандмауэра Windows на удалённых компьютерах.
- пакетные сценарии для массовой установки MSU-обновлений, развёртывания MSI и удаления DNS-записей.
- получение журналов событий с удалённых компьютеров.

## Ключевые функции модуля

- `Remove-AppOnRemotePC`
- `Find-KBOnRemotePC`
- `Get-InstalledWindowsUpdate`
- `Install-WindowsUpdateOnRemotePC`
- `Install-MsiOnRemotePC`
- `Install-ExeOnRemotePC`
- `Start-WsusAgent`
- `Get-WinBuild`
- `Copy-ToRemotePC`
- `Copy-ToRemotePCWithSession`
- `Get-LocalAdmin`
- `Get-LocalFile`
- `Start-RemoteProgram`
- `Get-AppFromRemotePC`
- `Get-EventLogRemotePC`
- `Disable-ServiceOnRemotePC`
- `Start-ServiceOnRemotePC`
- `Enable-ServiceOnRemotePC`
- `Set-ServiceStartupTypeOnRemotePC`
- `Get-ServiceStartupTypeOnRemotePC`
- `Get-ServiceStatusOnRemotePC`
- `Repair-Winrm`
- `Disable-WindowsFirewallOnRemotePC`
- `Enable-WindowsFirewallOnRemotePC`
- `Enable-RemoteRegistryOnRemotePC`
- `Disable-RemoteRegistryOnRemotePC`

## Требования

- Windows PowerShell 5.1 или PowerShell 7+
- доступ к управляемым компьютерам в домене;
- включённый удалённый доступ к узлам (`WinRM` / PowerShell Remoting);
- права администратора или необходимые разрешения на целевых машинах;
- модуль Active Directory, если используются функции поиска компьютеров или сценарий пакетного запуска проверки WSUS;
- административные права на целевых компьютерах для операций настройки системы и управления службами.

Модуль и вспомогательный сценарий рассчитаны на выполнение с Windows-компьютера в доменной среде. Для вспомогательных функций поиска компьютеров импортируйте Active Directory и dot-source helper:

```powershell
Import-Module ActiveDirectory
. ./Find-PCbyUser.Helpers.ps1
Find-PCbyUser -Username "ivanov"
Find-PCbyUserInDescription -Username "ivanov"
```

## Пример использования

```powershell
Import-Module ./remotemgmt.psm1

Get-WinBuild -ComputerName PC01
Get-LocalAdmin -ComputerName PC01
Copy-ToRemotePC -ComputerName PC01 -SourcePath "C:\Temp\setup.msi" -RemotePath "C$\Temp"
Copy-ToRemotePCWithSession -ComputerName PC01 -SourcePath "C:\Temp\setup.msi" -RemotePath "C:\Temp"
Start-ServiceOnRemotePC -ComputerName PC01 -ServiceName "wuauserv"
Start-WsusAgent -ComputerName PC01
$result = Install-WindowsUpdateOnRemotePC -ComputerName PC01 -UpdatePath "C:\Updates\windows-update.msu"
$result.Status     # Installed, RebootRequired, AlreadyInstalled, NotApplicable, Cancelled, AccessDenied, Timeout, Failed
$result.Success    # $true для Installed, RebootRequired и AlreadyInstalled
$result.ExitCode   # код возврата DISM (или expand.exe при ошибке распаковки MSU)
$result.Verified   # $true/$false/$null — найден ли KB через Get-HotFix
Install-MsiOnRemotePC -ComputerName PC01 -MsiPath "C:\Packages\app.msi" -MsiArgs "/quiet"
$result = Install-ExeOnRemotePC -ComputerName PC01 -ExePath "C:\Packages\setup.exe" -ExeArgs "/quiet /norestart"
$result.Status       # Installed, RebootRequired или Failed
$result.ExitCode     # код завершения установщика
Repair-Winrm -ComputerName PC01
Disable-WindowsFirewallOnRemotePC -ComputerName PC01
Enable-WindowsFirewallOnRemotePC -ComputerName PC01
Enable-RemoteRegistryOnRemotePC -ComputerName PC01
Disable-RemoteRegistryOnRemotePC -ComputerName PC01
```

`Install-WindowsUpdateOnRemotePC` принимает файл `.msu`, в том числе расположенный в сетевом хранилище, доступном запускающей скрипт учётной записи. Файл передаётся на целевой компьютер в `%SystemRoot%\Temp` через сессию PowerShell Remoting (`Copy-Item -ToSession`), поэтому административная шара `C$` и SMB не требуются. MSU распаковывается командой `expand.exe -f:*`; найденные CAB-файлы устанавливаются через DISM (`/Online /Add-Package /PackagePath`). При наличии нескольких CAB сначала устанавливаются пакеты SSU. Таймаут `-TimeoutSeconds` (по умолчанию 1800 секунд) применяется к распаковке и установке каждого CAB. Временные файлы и каталог распаковки удаляются после выполнения.

Функции возвращают не `$true`/`$false`, а объект результата: `ComputerName`, `UpdatePath`, `Status`, `Success`, `ExitCode`, `NeedsReboot`, `Verified`, `Duration`, `Message`. Код возврата DISM преобразуется в `Status`: `3010` → `RebootRequired`, `0x80070005` → `AccessDenied`. При `AccessDenied` проверьте, что учётная запись WinRM входит в локальную группу `Administrators` и не ограничена настройками WinRM/JEA. Если в имени файла есть номер KB (например `windows10.0-kb5044284-x64.msu`), после установки выполняется проверка `Get-HotFix`; отсутствие KB там не считается провалом установки, но отражается в `Verified` и `Message`, потому что часть обновлений не попадает в `Win32_QuickFixEngineering` до перезагрузки.

В журнале операций фиксируется итог вызова: для неуспешной установки в `Message` попадают `Status` и причина, для успешной — `Succeeded`.

`Install-MsiOnRemotePC` устанавливает MSI, который уже лежит на целевом компьютере: `-MsiPath` — полный путь на целевой машине, `-MsiArgs` — дополнительные ключи `msiexec`, `-TimeoutSeconds` — предельное время ожидания (по умолчанию 1800 секунд). Функция проверяет доступность компьютера и возвращает `$true`/`$false`; коды `3010` и `1641` считаются успешной установкой с предупреждением о необходимой перезагрузке. Доставить файл на целевую машину можно заранее через `Copy-ToRemotePC`.

## Установка EXE-пакетов

`Install-ExeOnRemotePC` и сценарий `deployexeonpc.ps1` копируют локальный EXE-файл на целевые компьютеры через PowerShell Remoting, запускают установщик с указанными аргументами, ждут завершения и удаляют временный файл. Сценарию передайте либо `-ComputerName`, либо UTF-8-файл со списком компьютеров (`-ComputerListFile`):

```powershell
.\deployexeonpc.ps1 -ExePath C:\Packages\setup.exe -ExeArgs '/quiet /norestart' -ComputerName PC01,PC02
.\deployexeonpc.ps1 -ExePath C:\Packages\setup.exe -ExeArgs '/S' -ComputerListFile .\computers.txt -ResultPath .\install-results.csv
.\deployexeonpc.ps1 -ExePath C:\Packages\setup.exe -ComputerName PC01 -WhatIf
```

Ключи тихой установки зависят от производителя; укажите их в `-ExeArgs` (например, `/quiet`, `/S` или другие поддерживаемые установщиком). Таймаут ожидания по умолчанию — 1800 секунд, его можно изменить через `-TimeoutSeconds`. Возвращаемый объект содержит компьютер, статус, код завершения и признак перезагрузки. Коды `0`, `3010` и `1641` считаются успешными; `3010`/`1641` отмечаются как требующие перезагрузки. Сценарий поддерживает `-WhatIf`, необязательный JSONL-журнал `-LogPath` и CSV-отчёт `-ResultPath`.

## Создание пользователя Active Directory

`create-ad-user-gui.ps1` открывает Windows Forms для создания одного пользователя в Active Directory. Запускать в Windows PowerShell 5.1 на доменном компьютере с RSAT-модулем `ActiveDirectory` и правами на создание пользователей в целевом OU и изменение группы `role_Domain_User`:

```powershell
.\create-ad-user-gui.ps1
```

Если сценарий сообщает, что `ActiveDirectory` не найден, проверьте версию PowerShell, пути поиска модулей и доступность модуля именно в той сессии, из которой запускается сценарий:

```powershell
$PSVersionTable.PSVersion
Get-Module -ListAvailable -Name ActiveDirectory
$env:PSModulePath -split ';'
```

На Windows 10/11 установите компонент RSAT из PowerShell от имени администратора, затем откройте новую сессию PowerShell и повторите проверку:

```powershell
Add-WindowsCapability -Online -Name Rsat.ActiveDirectory.DS-LDS.Tools~~~~0.0.1.0
Get-Module -ListAvailable -Name ActiveDirectory
Import-Module ActiveDirectory
```

На Windows Server установите модуль командой `Install-WindowsFeature -Name RSAT-AD-PowerShell` из PowerShell от имени администратора. Если модуль уже установлен, но не находится, сравните `$env:PSModulePath` и `$PSVersionTable.PSVersion` в сессии запуска с сессией, где `Get-Module -ListAvailable -Name ActiveDirectory` его обнаруживает. Ошибка `Import-Module` после успешного поиска выводится отдельно.

Заполните фамилию, имя, отчество, e-mail, должность, отдел и табельный номер. E-mail должен быть в домене `ckbm.ru`, а его часть до `@` должна содержать не более 20 латинских букв, цифр, точек, дефисов или символов подчёркивания. Она используется как `SamAccountName`; полный адрес задаётся в UPN и поле e-mail. Имя в Active Directory объединяет имя и отчество, полное имя формируется как «Фамилия Имя Отчество».

Сценарий создает включенную учетную запись с обязательной сменой пароля при первом входе, заполняет компанию `ЦКБМ` и тип сотрудника `Основные`, помещает пользователя в `OU=New Object,OU=Domain Objects,DC=atom,DC=local` и добавляет его в `role_Domain_User`. В форме можно настроить длину пароля (от 15 символов), включить или исключить строчные и заглавные латинские буквы, цифры и спецсимволы, а также задать пул символов каждого типа. Пулы букв принимают только латинские буквы соответствующего регистра, пул цифр — цифры, пул спецсимволов — печатные ASCII-символы без букв, цифр и пробелов. Для цифр также задаются диапазон допустимых значений (от 0 до 9) и диапазон количества в пароле. По умолчанию включены все типы символов, используются стандартные алфавиты и пул спецсимволов, длина составляет 15 символов, допустимы цифры от 0 до 9 и от 1 до 12 цифр. Настройки, которые не позволяют сформировать пароль заданной длины со всеми выбранными типами символов, отклоняются до создания учетной записи.

Данные результата добавляются в UTF-8 CSV-файл `AD-Create.csv` рядом со сценарием с колонками `ФИО`, `ADLogin`, `PASSWORD`. Файл содержит пароль в открытом виде; сценарий ограничивает NTFS ACL текущей учетной записью, локальными администраторами и SYSTEM. Храните CSV в защищенном каталоге и удалите его после безопасной передачи учетных данных. Учетной записи запуска нужны права записи в каталог сценария.

Тесты функций подготовки данных, генерации пароля и CSV-результата запускаются из корня репозитория командой `Invoke-Pester .\tests\New-ADUser.Helpers.Tests.ps1`.

## Пакетная установка MSU-обновлений

Сценарий `installwinupdatefromfile.ps1` устанавливает автономные обновления `.msu` на группу компьютеров. Список берётся из файла, группы Active Directory (с вложенными группами) или из домена (только включённые компьютеры Windows). Можно указать один файл для всех целевых машин или папку с отдельными пакетами для Windows 10 1809 и 21H2: в имени каждого файла из папки должен быть указан соответствующий выпуск, например `update-1809.msu` и `update-21H2.msu`.

```powershell
.\installwinupdatefromfile.ps1 -UpdateFilePath C:\Updates\KB5044284.msu -AdGroupName Workstations
.\installwinupdatefromfile.ps1 -UpdateFilePath C:\Updates -ComputerListFile C:\Updates\computers.txt -DryRun
.\installwinupdatefromfile.ps1 -UpdateFilePath C:\Updates -ComputerListFile C:\Updates\computers.txt -ThrottleLimit 10
```

Без параметров сценарий запрашивает путь к пакету и источник списка компьютеров. Перед обработкой проверяется доступность WinRM (`Test-WSMan`); недоступные компьютеры попадают в отчёт как `Unreachable`. При использовании папки сценарий определяет выпуск Windows удалённого компьютера и выбирает соответствующий MSU. В режиме `-DryRun` он выполняет проверки доступности и версии, выбирает пакет, но не копирует и не устанавливает обновление.

Компьютеры обрабатываются параллельно; `-ThrottleLimit` задаёт максимальное число одновременных обработчиков (по умолчанию 5, допустимо 1–64). Результаты и CSV сохраняются в исходном порядке списка. По завершении выводятся сводка по статусам и список компьютеров, требующих перезагрузки; CSV-отчёт `update_result_<дата>.csv` сохраняется в каталоге сценария. Если есть неуспешные компьютеры, сценарий завершается с кодом 1. Поддерживаются `-WhatIf` (одно подтверждение для всей группы), `-DryRun`, `-TimeoutSeconds`, `-ThrottleLimit`, `-LogPath` и `-SkipVerification`. Для графического запуска в Windows используйте `installwinupdatefromfile-gui.ps1`; тестовый запуск в GUI включён по умолчанию.

После установки пакетный сценарий опрашивает затронутые компьютеры и проверяет журнал событий `Установка` (Setup) для событий `Servicing / Event ID 4 / Level Info / System / DISM Package Manager Provider` по идентификатору KB из имени файла. Для успешных установок таймаут опроса использует значение `-TimeoutSeconds` (по умолчанию 30 минут).

Если установке требуется перезагрузка, на каждом компьютере создаётся разовая задача Планировщика заданий с перезагрузкой в 21:00: если текущее время уже после 21:00, задача назначается на следующий день. Залогиненному пользователю сразу выводится системное предупреждение через `msg.exe`. Параметры выполнения и результат проверок журнала сохраняются в CSV-отчёте.

## Массовое удаление DNS-записей

Сценарий `remove-dnsrecords.ps1` удаляет перечисленные в CSV записи прямых и обратных DNS-зон. Он обнаруживает контроллеры домена и находящиеся на них зоны, затем для каждой зоны выбирает один доступный DNS-сервер. Для запуска с рабочей станции нужны RSAT-модули PowerShell `ActiveDirectory` и `DnsServer`, сетевой доступ к DNS-серверам и права на изменение зон.

CSV должен быть в UTF-8 и содержать точные селекторы `ZoneName`, `Name`, `RecordType`, `RecordData`. Каждая строка задаёт одну запись; пустые и повторяющиеся строки отклоняются. Например:

```csv
ZoneName,Name,RecordType,RecordData
corp.example.com,server01,A,192.0.2.15
2.0.192.in-addr.arpa,15,PTR,server01.corp.example.com.
```

Для распространённых типов `RecordData` задаётся адресом для A/AAAA, целевым именем для CNAME/PTR/NS, `Preference MailExchange` для MX, `Priority Weight Port DomainName` для SRV и текстом для TXT. Для SOA используется порядок `SerialNumber PrimaryServer ResponsiblePerson RefreshInterval RetryDelay ExpireLimit MinimumTTL TimeToLive`; для других типов — компактное JSON-представление DNS-данных. Имена зоны, записи и DNS-имена в значении сравниваются без учёта регистра; данные TXT — с учётом регистра. Удаление выполняется только при ровно одном совпадении по зоне, имени, типу и данным. Отсутствующие и неоднозначные записи не удаляются и отмечаются в результате.

Сначала запустите предварительный просмотр, который ничего не изменяет:

```powershell
.\remove-dnsrecords.ps1 -CsvPath .\dns-records.csv -WhatIf
```

Для подтверждения операций при реальном запуске:

```powershell
.\remove-dnsrecords.ps1 -CsvPath .\dns-records.csv -Confirm
```

Для каждой зоны изменение отправляется только на один обнаруженный контроллер домена, чтобы не выполнять повторное удаление на репликах. Изменения AD-интегрированных зон распространяются согласно настроенной репликации AD; обычные зоны, не интегрированные с AD, автоматически между DNS-серверами не реплицируются.

## Пакетное развёртывание MSI

Сценарий `deploymsionpc.ps1` интерактивно развёртывает один MSI-пакет: можно ввести список компьютеров через запятую, выбрать компьютеры из группы Active Directory (включая вложенные группы) или все объекты компьютеров домена. Пакет передаётся по WinRM в `%SystemRoot%\Temp` целевой машины, устанавливается с ключом `/quiet` и удаляется после попытки установки. Административные шары и SMB для передачи MSI не используются.

```powershell
.\deploymsionpc.ps1 -LogPath "C:\Logs\remote-mgmt.jsonl"
.\deploymsionpc.ps1 -LogPath "C:\Logs\remote-mgmt.jsonl" -ThrottleLimit 10
```

Список компьютеров обрабатывается параллельно. Параметр `-ThrottleLimit` задаёт максимальное число одновременных обработчиков (по умолчанию 5, допустимо 1–64). Для запуска требуются модуль Active Directory, включённый PowerShell Remoting и права администратора на целевых компьютерах. В JSONL-журнал записываются начало и результат развёртывания для каждого компьютера, а также итоговая сводка; путь задаётся параметром `-LogPath` или переменной окружения `REMOTEMGMT_LOG_PATH`.

Сценарий передаёт файл через созданную WinRM-сессию и устанавливает его в той же сессии. Отдельная функция модуля `Install-MsiOnRemotePC` работает с MSI, который уже находится на целевой машине; для неё файл можно предварительно передать через `Copy-ToRemotePC`.

## Пакетный запуск проверки WSUS

В репозитории есть интерактивный сценарий `ForceWsusClientScanUpdates.ps1`. Он запускает поиск обновлений через модуль `remotemgmt` для списка компьютеров из файла, выбранной группы Active Directory или всего домена.

```powershell
Import-Module ActiveDirectory
.\ForceWsusClientScanUpdates.ps1
```

Можно заранее задать файл журнала:

```powershell
.\ForceWsusClientScanUpdates.ps1 -LogPath "C:\Logs\remote-mgmt.jsonl"
```

Сценарий выводит итоговое число успешно обработанных компьютеров и ошибок. Для выбора группы в пункте меню 2 должна быть настроена корректная SearchBase для домена и OU с группами.

## Журнал операций

Все публичные функции модуля и пакетные сценарии записывают JSON Lines-журнал: начало операции и её итог (`Succeeded` или `Failed`), локальное время ISO 8601 со смещением часового пояса (`Timestamp`), учетную запись процесса (`Account`), имя функции, целевой компьютер, параметры вызова и идентификатор операции. Поле `TimestampUtc` сохранено для совместимости. Аргументы, которые могут содержать секреты (например `ArgumentList` или `MsiArgs`), в журнале заменяются на `[REDACTED]`.

Для чтения журнала из CLI импортируйте модуль и используйте `Get-RemoteMgmtLog`. Команда поддерживает фильтры по периоду (`-From`, `-To`), статусу (`-Status`), действию (`-FunctionName`), компьютеру (`-ComputerName`) и учетной записи (`-Account`); текстовые фильтры могут быть частью значения:

```powershell
Import-Module .\remotemgmt.psm1
Get-RemoteMgmtLog -From (Get-Date).AddDays(-7) -Status Failed -ComputerName PC01 |
    Select-Object Timestamp, Account, ComputerName, Function, Status, OperationId, Message |
    Format-Table -AutoSize

Get-RemoteMgmtLog -LogPath 'C:\Logs\remote-mgmt.jsonl' -Account 'DOMAIN\ivanov'
```

Для просмотра с фильтрами и обновлением списка запустите в Windows отдельный GUI:

```powershell
.\view-remote-mgmt-log-gui.ps1
```

Просмотрщик показывает локальное время, учетную запись, действие, компьютер, статус, сообщение и идентификатор операции; старые записи без `Timestamp` или `Account` также читаются. По умолчанию журнал хранится в `%ProgramData%\RemoteMgmt\remote-mgmt.jsonl`. Чтобы указать другой путь, задайте переменную окружения `REMOTEMGMT_LOG_PATH` до запуска команд модуля или выберите файл в GUI. При ошибке записи журналирования функция выдаёт предупреждение; сама операция при этом продолжается.

## Назначение проекта

Проект создан для автоматизации административных операций в среде Windows с большим количеством компьютеров и серверов. Он помогает сократить время на рутинную поддержку инфраструктуры, снизить вероятность ошибок при ручном выполнении команд и стандартизировать процессы удалённого администрирования.
