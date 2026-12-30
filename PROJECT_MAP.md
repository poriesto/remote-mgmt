# Карта проекта `remote-mgmt`

## Назначение

Набор PowerShell-модуля и сценариев для удалённого администрирования Windows-компьютеров в домене Active Directory: инвентаризация, приложения, обновления, службы, WinRM/реестр/брандмауэр и пакетные операции.

## Структура и связи

```mermaid
flowchart TD
    M[remotemgmt.psm1<br/>Основной модуль] --> H[RemoteMgmt.ScriptHelpers.ps1<br/>общие журналирование и утилиты]
    P[Пользовательские команды] --> M
    M --> F[Функции управления ОС, ПО,<br/>службами и обновлениями]
    M --> L[JSONL-журнал + Get-RemoteMgmtLog]

    U[installwinupdatefromfile.ps1] --> M
    U --> H
    UG[installwinupdatefromfile-gui.ps1] --> U
    X[deployexeonpc.ps1] --> M
    X --> H
    I[deploymsionpc.ps1] --> M
    I --> H
    W[ForceWsusClientScanUpdates.ps1] --> M
    W --> H
    LG[view-remote-mgmt-log-gui.ps1] --> M

    D[remove-dnsrecords.ps1] --> DH[DnsRecordRemoval.Helpers.ps1]
    A[create-ad-user-gui.ps1] --> AH[New-ADUser.Helpers.ps1]
    Find[Поиск компьютера пользователя] --> FH[Find-PCbyUser.Helpers.ps1]

    T[tests/] -. Pester .-> M
    T -.-> DH
    T -.-> AH
    T -.-> FH
    R[README.md] -. описание и примеры .-> M
```

## Компоненты

### Основной модуль

[remotemgmt.psm1](./remotemgmt.psm1) экспортирует 27 команд (26 административных команд и `Get-RemoteMgmtLog`). Их удобно рассматривать по областям:

- **Файлы и выполнение:** `Copy-ToRemotePC`, `Copy-ToRemotePCWithSession`, `Start-RemoteProgram`.
- **Информация о ПК:** `Get-LocalAdmin`, `Get-LocalFile`, `Get-WinBuild`, `Get-EventLogRemotePC`.
- **Приложения и обновления:** `Get-InstalledWindowsUpdate`, `Find-KBOnRemotePC`, `Get-AppFromRemotePC`, `Remove-AppOnRemotePC`, `Install-WindowsUpdateOnRemotePC`, `Install-MsiOnRemotePC`, `Install-ExeOnRemotePC`, `Start-WsusAgent`.
- **Службы:** получение статуса/типа запуска и включение, отключение, запуск, настройка типа запуска.
- **Подключение и безопасность ОС:** `Repair-Winrm`, управление Windows Firewall и Remote Registry.
- **Журнал:** публичные вызовы обёрнуты журналированием начала и результата; чувствительные аргументы маскируются. `Get-RemoteMgmtLog` читает JSONL с фильтрами.

Внутри модуля находятся непубличные помощники установки MSU/CAB/EXE, управления WinRM-сессией, интерпретации exit code и подготовки результата. Экспорт задаётся в `$publicFunctions` и `Export-ModuleMember`.

[RemoteMgmt.ScriptHelpers.ps1](./RemoteMgmt.ScriptHelpers.ps1) содержит общий журнал для пакетных сценариев и вспомогательные функции (в частности, извлечение KB из имени пакета). Его dot-source используют модуль и некоторые сценарии.

### Сценарии

| Файл | Роль | Связи |
|---|---|---|
| [installwinupdatefromfile.ps1](./installwinupdatefromfile.ps1) | Пакетный MSU install: выбор компьютеров и пакета, проверки, параллельная обработка, отчёт/перезагрузка | Импортирует модуль и общие helpers |
| [installwinupdatefromfile-gui.ps1](./installwinupdatefromfile-gui.ps1) | GUI для пакетной установки MSU | Запускает CLI-сценарий |
| [deploymsionpc.ps1](./deploymsionpc.ps1) | Пакетное развёртывание MSI через WinRM | Модуль, AD, общие helpers |
| [deployexeonpc.ps1](./deployexeonpc.ps1) | Пакетное развёртывание EXE | Модуль, общие helpers |
| [ForceWsusClientScanUpdates.ps1](./ForceWsusClientScanUpdates.ps1) | Запуск поиска обновлений WSUS на группе ПК | Модуль, общие helpers, ActiveDirectory |
| [remove-dnsrecords.ps1](./remove-dnsrecords.ps1) | Проверяемое массовое удаление DNS-записей из CSV | `DnsRecordRemoval.Helpers.ps1`, RSAT AD/DNS |
| [create-ad-user-gui.ps1](./create-ad-user-gui.ps1) | GUI создания AD-пользователя и сохранения результата | `New-ADUser.Helpers.ps1`, ActiveDirectory |
| [view-remote-mgmt-log-gui.ps1](./view-remote-mgmt-log-gui.ps1) | GUI просмотра и фильтрации журнала | Основной модуль |
| [geteventlogremotepc.ps1](./geteventlogremotepc.ps1) | Отдельный сценарий получения событий удалённого ПК | Самостоятельный сценарий |
| [Set-WindowsUpdate.ps1](./Set-WindowsUpdate.ps1) | Отдельный сценарий установки/проверки обновлений с логом и отчётом | Самостоятельная логика |

### Вспомогательные файлы

- [DnsRecordRemoval.Helpers.ps1](./DnsRecordRemoval.Helpers.ps1) — импорт/валидация манифеста, инвентаризация DNS-серверов и зон, сопоставление и удаление записей.
- [New-ADUser.Helpers.ps1](./New-ADUser.Helpers.ps1) — подготовка данных, генерация пароля, CSV-результат и ACL.
- [Find-PCbyUser.Helpers.ps1](./Find-PCbyUser.Helpers.ps1) — поиск компьютеров по пользователю/описанию; отдельный helper, не экспорт основного модуля.

### Тесты и документация

[tests/](./tests/) содержит Pester-наборы для основного модуля, удаления DNS, AD helpers и поиска ПК. Основной пользовательский справочник — [README.md](./README.md); он включает примеры, требования и описание сценариев.

## Главные потоки

1. **Одна команда:** импорт `remotemgmt.psm1` → вызов экспортированной функции → удалённый PowerShell/системная команда → структурированный результат → JSONL-события операции.
2. **Пакетное обновление:** GUI (опционально) → `installwinupdatefromfile.ps1` → выбор цели/пакета → проверка WinRM и версии → модульная установка → проверка события установки → CSV-сводка и, при необходимости, запланированная перезагрузка.
3. **Пакетная установка MSI/EXE:** сценарий выбирает цели из списка/AD → WinRM-передача или установка → журнал по компьютерам и итоговая сводка.
4. **DNS/AD GUI:** отдельные сценарии переиспользуют свои helpers; это самостоятельные подсистемы и не входят в экспортируемый API основного модуля.

## Границы проекта

- Основной API — только функции из `$publicFunctions` плюс `Get-RemoteMgmtLog`; наличие функции в файле само по себе не означает её экспорт.
- Проект ориентирован на Windows PowerShell 5.1 и PowerShell 7+ (согласно README/комментариям модуля). Для сценариев AD/DNS необходимы соответствующие RSAT-модули и права.
- Рядом с основным модулем существуют самостоятельные сценарии; не все они являются тонкими оболочками вокруг модуля.
