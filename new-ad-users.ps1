<#
.SYNOPSIS
    CSV faylidan Active Directory foydalanuvchilarini ommaviy yaratadi.

.DESCRIPTION
    Har bir qator uchun foydalanuvchi yaratadi, kerakli OU ga joylashtiradi va
    guruhlarga qo'shadi. Mavjud foydalanuvchilar o'tkazib yuboriladi.
    Barcha amallar log faylga yoziladi.

.PARAMETER CsvPath
    Kirish CSV fayli. Ustunlar: FirstName,LastName,SamAccountName,OU,Groups,Password

.PARAMETER LogPath
    Log fayl manzili. Standart: .\ad-import-<sana>.log

.EXAMPLE
    .\new-ad-users.ps1 -CsvPath .\users.csv -WhatIf
    Hech narsa o'zgartirmasdan nima bo'lishini ko'rsatadi.

.EXAMPLE
    .\new-ad-users.ps1 -CsvPath .\users.csv
    Foydalanuvchilarni haqiqatda yaratadi.

.NOTES
    Talab: RSAT ActiveDirectory moduli, domenda yozish huquqi.
    Muallif: Akbarov Mustafo | devstack.uz
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true)]
    [ValidateScript({ Test-Path $_ })]
    [string]$CsvPath,

    [string]$LogPath = ".\ad-import-$(Get-Date -Format 'yyyy-MM-dd').log"
)

Import-Module ActiveDirectory -ErrorAction Stop

function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    $line = "{0} [{1}] {2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Add-Content -Path $LogPath -Value $line
    switch ($Level) {
        'ERROR' { Write-Host $line -ForegroundColor Red }
        'WARN'  { Write-Host $line -ForegroundColor Yellow }
        default { Write-Host $line }
    }
}

$users = Import-Csv -Path $CsvPath -Encoding UTF8
Write-Log "Boshlandi. CSV: $CsvPath, qatorlar: $($users.Count)"

$created = 0; $skipped = 0; $failed = 0

foreach ($u in $users) {

    if ([string]::IsNullOrWhiteSpace($u.SamAccountName)) {
        Write-Log "Bo'sh SamAccountName, qator o'tkazib yuborildi" 'WARN'
        $skipped++
        continue
    }

    # Foydalanuvchi allaqachon bormi?
    $exists = Get-ADUser -Filter "SamAccountName -eq '$($u.SamAccountName)'" -ErrorAction SilentlyContinue
    if ($exists) {
        Write-Log "$($u.SamAccountName) allaqachon mavjud, o'tkazib yuborildi" 'WARN'
        $skipped++
        continue
    }

    $displayName = "$($u.FirstName) $($u.LastName)".Trim()
    $password    = if ($u.Password) { $u.Password } else { "Uz$(Get-Random -Minimum 100000 -Maximum 999999)!" }

    $params = @{
        Name                  = $displayName
        GivenName             = $u.FirstName
        Surname               = $u.LastName
        SamAccountName        = $u.SamAccountName
        UserPrincipalName     = "$($u.SamAccountName)@$((Get-ADDomain).DNSRoot)"
        DisplayName           = $displayName
        Path                  = $u.OU
        AccountPassword       = (ConvertTo-SecureString $password -AsPlainText -Force)
        Enabled               = $true
        ChangePasswordAtLogon = $true
    }

    if ($PSCmdlet.ShouldProcess($u.SamAccountName, "AD foydalanuvchisini yaratish")) {
        try {
            New-ADUser @params -ErrorAction Stop
            Write-Log "Yaratildi: $($u.SamAccountName) | parol: $password"
            $created++

            if ($u.Groups) {
                foreach ($g in ($u.Groups -split ';')) {
                    $g = $g.Trim()
                    if ($g) {
                        try {
                            Add-ADGroupMember -Identity $g -Members $u.SamAccountName -ErrorAction Stop
                            Write-Log "  -> $g guruhiga qo'shildi"
                        } catch {
                            Write-Log "  -> $g guruhiga qo'shib bo'lmadi: $($_.Exception.Message)" 'ERROR'
                        }
                    }
                }
            }
        } catch {
            Write-Log "XATO $($u.SamAccountName): $($_.Exception.Message)" 'ERROR'
            $failed++
        }
    }
}

Write-Log "Yakunlandi. Yaratildi: $created, o'tkazildi: $skipped, xato: $failed"
