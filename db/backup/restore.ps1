#Requires -Version 5.1
<#
.SYNOPSIS
    Восстанавливает базу из дампа pg_dump в указанную (новую) базу.

.DESCRIPTION
    По умолчанию восстанавливает в отдельную базу hotel_restore_test, чтобы
    проверка не затрагивала рабочую. Для восстановления поверх существующей
    базы нужно явно указать -Force.

.EXAMPLE
    .\db\backup\restore.ps1 -DumpFile .\db\backup\dumps\hotel_db-20261130-200000.dump
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$DumpFile,
    [string]$TargetDb = 'hotel_restore_test',
    [string]$DbHost = 'localhost',
    [int]$Port = 5432,
    [string]$DbUser = 'postgres',
    [string]$PgBin = '',
    [switch]$Force
)

$ErrorActionPreference = 'Continue'

function Resolve-PgTool {
    param([string]$Name, [string]$Explicit)

    if ($Explicit) {
        $path = Join-Path $Explicit "$Name.exe"
        if (Test-Path $path) { return $path }
        throw "Не найден $Name.exe в каталоге: $Explicit"
    }

    $fromPath = Get-Command "$Name.exe" -ErrorAction SilentlyContinue
    if ($fromPath) { return $fromPath.Source }

    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, 'E:\Programms')) {
        if ($root -and (Test-Path $root)) {
            $found = Get-ChildItem -Path $root -Filter "$Name.exe" -Recurse -Depth 4 -ErrorAction SilentlyContinue |
                Sort-Object FullName -Descending |
                Select-Object -First 1
            if ($found) { return $found.FullName }
        }
    }
    throw "$Name.exe не найден. Укажите каталог через -PgBin."
}

if (-not (Test-Path $DumpFile)) { throw "Файл дампа не найден: $DumpFile" }

$pgRestore = Resolve-PgTool -Name 'pg_restore' -Explicit $PgBin
$createdb  = Resolve-PgTool -Name 'createdb'  -Explicit $PgBin
$dropdb    = Resolve-PgTool -Name 'dropdb'    -Explicit $PgBin

Write-Host "pg_restore: $pgRestore"
Write-Host "dump:       $DumpFile"
Write-Host "target db:  $TargetDb @ $DbHost`:$Port"

if ($TargetDb -ne 'hotel_restore_test' -and -not $Force) {
    throw "Восстановление в базу '$TargetDb' требует явного -Force (защита от перезаписи рабочей базы)."
}

# Пересоздаём целевую базу, чтобы результат не зависел от прошлых прогонов.
& $dropdb -w -h $DbHost -p $Port -U $DbUser --if-exists $TargetDb 2>&1 | Out-Null
$out = & $createdb -w -h $DbHost -p $Port -U $DbUser $TargetDb 2>&1
if ($LASTEXITCODE -ne 0) { throw "createdb: $($out -join ' ')" }

$out = & $pgRestore -w -h $DbHost -p $Port -U $DbUser -d $TargetDb --no-owner --no-privileges $DumpFile 2>&1
if ($LASTEXITCODE -ne 0) {
    throw "pg_restore завершился с кодом $LASTEXITCODE`n$($out -join "`n")"
}

Write-Host 'восстановление завершено'
Write-Output $TargetDb
