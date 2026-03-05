<#
.SYNOPSIS
    Genereerib 5 juhuslikku kasutajakontot ja haldab neid süsteemis (lisa/kustuta).
.DESCRIPTION
    Kombineeritud skript: osa 1 (kasutajate loomine) + osa 2 (haldus).
    Töötab PowerShell 5.1 & 7.x.
#>

# --- UTF-8 KONSOOL ---
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

# --- 1. GENEREERIMINE: Juhuslikud kasutajad CSV faili ---
$SisendFailid = @{
    Eesnimed    = "Eesnimed.txt"
    Perenimed   = "Perenimed.txt"
    Kirjeldused = "Kirjeldused.txt"
    OutputCSV   = "new_users_accounts.csv"
}

# Kontrollime sisendfaile
foreach ($f in $SisendFailid.GetEnumerator()) {
    if ($f.Name -ne "OutputCSV" -and !(Test-Path $f.Value)) {
        Write-Warning "Sisendfail puudub: $($f.Value)"
        exit
    }
}

$Eesnimed = Get-Content $SisendFailid.Eesnimed -Encoding UTF8
$Perenimed = Get-Content $SisendFailid.Perenimed -Encoding UTF8
$Kirjeldused = Get-Content $SisendFailid.Kirjeldused -Encoding UTF8

function Remove-Diacritics { param([string]$txt)
    $norm = $txt.Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object Text.StringBuilder
    $norm.ToCharArray() | ForEach-Object { if([Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne 'NonSpacingMark'){ [void]$sb.Append($_) } }
    return $sb.ToString()
}

function Get-CleanUsername { param([string]$name)
    $tmp = Remove-Diacritics $name
    return ($tmp.ToLower() -replace '[^a-z0-9]', '')
}

function Get-RandomPassword {
    $len = Get-Random -Minimum 5 -Maximum 9
    $chars = "abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    return -join ((1..$len) | ForEach-Object { $chars[(Get-Random -Maximum $chars.Length)] })
}

# Staatiline parool või juhuslik
Clear-Host
$GlobalPass = Read-Host "Sisesta staatiline parool, juhusel vajuta Enter = juhuslikud paroolid"
Start-Sleep -Seconds 1

$UserList = New-Object System.Collections.Generic.List[PSObject]
1..5 | ForEach-Object {
    $F = $Eesnimed | Get-Random
    $L = $Perenimed | Get-Random
    $D = $Kirjeldused | Get-Random
    $UName = Get-CleanUsername $F + "." + Get-CleanUsername $L
    $Pass = if($GlobalPass){$GlobalPass}else{Get-RandomPassword}
    $obj = [PSCustomObject]@{
        Eesnimi = $F
        Perenimi = $L
        Kasutajanimi = $UName
        Parool = $Pass
        Kirjeldus = $D
    }
    $UserList.Add($obj)
}

$UserList | Export-Csv -Path $SisendFailid.OutputCSV -Delimiter ";" -NoTypeInformation -Encoding UTF8 -Force
Write-Host "`nCSV genereeritud: $($SisendFailid.OutputCSV)" -ForegroundColor Cyan
Write-Host "Loodud kasutajad:" -ForegroundColor Yellow
$UserList | Select-Object @{Name='Nimi';Expression={"$($_.Eesnimi) $($_.Perenimi)"}},Kasutajanimi | Format-Table -AutoSize

# --- 2. Admin Haldus ---
$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]"Administrator")
if (-not $IsAdmin){Write-Warning "Peab olema admin"; exit}

$CsvFail = $SisendFailid.OutputCSV
$CsvAndmed = if(Test-Path $CsvFail){Import-Csv $CsvFail -Delimiter ";"} else { @() }
$SystemUsers = "Administrator","Guest","DefaultAccount","WDAGUtilityAccount"
$CurrentUser = [Environment]::UserName

$Jatka = $true
while($Jatka){
    Clear-Host
    Write-Host "--- KASUTAJATE HALDUS ---" -ForegroundColor Cyan
    Write-Host "[L] Lisa kasutajad CSV failist"
    Write-Host "[K] Kustuta kasutaja"
    Write-Host "[X] End"
    $Valik = Read-Host "Kirjuta taht"

    if($Valik -match '^(l|L)$'){
        if($CsvAndmed.Count -eq 0){Write-Warning "CSV tühi"; Start-Sleep 2; continue}
        foreach($Rida in $CsvAndmed){
            $U = $Rida.Kasutajanimi
            if([string]::IsNullOrWhiteSpace($U)){continue}
            $FName = "$($Rida.Eesnimi) $($Rida.Perenimi)"
            $Desc = $Rida.Kirjeldus
            $Pass = $Rida.Parool
            if($U.Length -gt 20){Write-Warning "Nimi liiga pikk: $U"; continue}
            if($Desc.Length -gt 48){$Desc = $Desc.Substring(0,48)}
            $Exists = $false
            try { if(Get-LocalUser -Name $U -ErrorAction Stop){$Exists=$true} } catch { $Exists = ($LASTEXITCODE -eq 0) }
            if($Exists){Write-Warning "$U juba olemas"; continue}

            try {
                $S = ConvertTo-SecureString $Pass -AsPlainText -Force
                New-LocalUser -Name $U -Password $S -FullName $FName -Description $Desc -ErrorAction Stop | Out-Null
                Add-LocalGroupMember -Group "Users" -Member $U
                ([ADSI]"WinNT://./$U,user").PasswordExpired = 1
                Write-Host "OK: $U loodud" -ForegroundColor Green
            } catch {
                $Null = & net user $U $Pass /ADD /FULLNAME:"$FName" /COMMENT:"$Desc" /LOGONPASSWORDCHG:YES 2>&1
                if($LASTEXITCODE -eq 0){Write-Host "OK CMD: $U loodud" -ForegroundColor Green}
                else{Write-Error "Viga $U loomisel"}
            }
        }
        Write-Host "Lisamine lõppenud. ENTER" ; Read-Host
    }
    elseif($Valik -match '^(k|K)$'){
        Clear-Host
        $AllUsers=@()
        try{$AllUsers = Get-LocalUser | Where-Object{ $_.Name -notin $SystemUsers -and $_.Name -ne $CurrentUser }} catch {}
        if($AllUsers.Count -eq 0){Write-Warning "Kustutatavaid pole"; Start-Sleep 2; continue}
        for($i=0;$i -lt $AllUsers.Count;$i++){Write-Host "[$($i+1)] $($AllUsers[$i].Name)"}
        $Choice=Read-Host "Sisesta number voi ALL"
        if($Choice -match '^(x|X)$'){continue}
        elseif($Choice -eq 'ALL'){
            foreach($U in $AllUsers){
                try{Remove-LocalUser -Name $U.Name -ErrorAction Stop} catch { & net user $U.Name /DELETE 2>$null }
                $Kodu = "C:\Users\$($U.Name)"
                if(Test-Path $Kodu){Remove-Item $Kodu -Recurse -Force -ErrorAction SilentlyContinue}
            }
            Write-Host "Kustutamine valmis. ENTER"; Read-Host
        }
        elseif($Choice -match '^\d+$'){
            $Idx = [int]$Choice - 1
            if($Idx -ge 0 -and $Idx -lt $AllUsers.Count){
                $U = $AllUsers[$Idx].Name
                try{Remove-LocalUser -Name $U -ErrorAction Stop} catch { & net user $U /DELETE 2>$null }
                $Kodu = "C:\Users\$U"
                if(Test-Path $Kodu){Remove-Item $Kodu -Recurse -Force -ErrorAction SilentlyContinue}
                Write-Host "$U kustutatud. ENTER"; Read-Host
            }
        }
    }
    elseif($Valik -match '^(x|X)$'){ $Jatka=$false }
}