#Requires -Version 5.1
<#
.SYNOPSIS
    Сверяет восстановленную базу с источником: количество строк и контрольные
    суммы по основным таблицам.

.EXAMPLE
    .\db\backup\verify.ps1 -SourceDb hotel_db -TargetDb hotel_restore_test
#>
[CmdletBinding()]
param(
    [string]$SourceDb = 'hotel_db',
    [string]$TargetDb = 'hotel_restore_test',
    [string]$DbHost = 'localhost',
    [int]$Port = 5432,
    [string]$DbUser = 'postgres',
    [string]$PgBin = ''
)

$ErrorActionPreference = 'Continue'

function Resolve-Psql {
    param([string]$Explicit)
    if ($Explicit) {
        $path = Join-Path $Explicit 'psql.exe'
        if (Test-Path $path) { return $path }
        throw "Не найден psql.exe в каталоге: $Explicit"
    }
    $fromPath = Get-Command 'psql.exe' -ErrorAction SilentlyContinue
    if ($fromPath) { return $fromPath.Source }
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, 'E:\Programms')) {
        if ($root -and (Test-Path $root)) {
            $found = Get-ChildItem -Path $root -Filter 'psql.exe' -Recurse -Depth 4 -ErrorAction SilentlyContinue |
                Sort-Object FullName -Descending |
                Select-Object -First 1
            if ($found) { return $found.FullName }
        }
    }
    throw 'psql.exe не найден. Укажите каталог через -PgBin.'
}

$psql = Resolve-Psql -Explicit $PgBin

$statsSql = @"
select 'audit_log|' || count(*) from audit_log
union all select 'booking_rooms|' || count(*) || '|' || coalesce(sum(price_at_booking), 0) from booking_rooms
union all select 'booking_services|' || count(*) || '|' || coalesce(sum(quantity), 0) from booking_services
union all select 'bookings|' || count(*) || '|' || coalesce(sum(total_amount), 0) from bookings
union all select 'clients|' || count(*) from clients
union all select 'rooms|' || count(*) from rooms
order by 1
"@

function Get-Stats {
    param([string]$Database)
    $rows = & $psql -w -h $DbHost -p $Port -U $DbUser -d $Database -t -A -c $statsSql 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Ошибка чтения $Database`: $($rows -join ' ')" }
    return @($rows | Where-Object { $_ })
}

$source = Get-Stats -Database $SourceDb
$target = Get-Stats -Database $TargetDb

Write-Host ("{0,-20} {1,-30} {2}" -f 'таблица', $SourceDb, $TargetDb)
$mismatch = 0
for ($i = 0; $i -lt $source.Count; $i++) {
    $left = $source[$i]
    $right = if ($i -lt $target.Count) { $target[$i] } else { '(нет)' }
    $mark = if ($left -eq $right) { '  ' } else { '≠ '; $mismatch++ }
    Write-Host ("{0}{1,-20} {2,-30} {3}" -f $mark, ($left -split '\|')[0], $left, $right)
}

if ($mismatch -eq 0 -and $source.Count -eq $target.Count) {
    Write-Host ''
    Write-Host 'СВЕРКА ПРОЙДЕНА: состав и суммы совпадают.' -ForegroundColor Green
    exit 0
}

Write-Host ''
Write-Host "СВЕРКА НЕ ПРОЙДЕНА: расхождений $mismatch." -ForegroundColor Red
exit 1
