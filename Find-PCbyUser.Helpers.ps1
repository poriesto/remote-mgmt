function Find-PCbyUser {
    param (
        [string]$Username
    )

    try {
        Get-ADComputer -Filter { LastLogonUser -eq $Username } -Properties LastLogonUser |
            Select-Object -ExpandProperty Name
    }
    catch {
        Write-Warning "Ошибка при поиске компьютера для пользователя $Username : $_"
        return $false
    }
}

function Find-PCbyUserInDescription {
    param (
        [string]$Username
    )

    try {
        $descriptionFilter = "*$Username*"
        Get-ADComputer -Filter { Description -like $descriptionFilter } -Properties Description |
            Select-Object -ExpandProperty Name
    }
    catch {
        Write-Warning "Ошибка при поиске компьютера для пользователя $Username : $_"
        return $false
    }
}
