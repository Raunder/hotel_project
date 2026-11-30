#Requires -Version 5.1
<#
.SYNOPSIS
    Применяет SQL-миграции объектов БД из каталога db/migrations.

.DESCRIPTION
    Гибридная схема миграций: таблицы и ограничения создаёт Django, а функции,
    триггеры, представления и роли — эти SQL-файлы. Скрипт ведёт учёт в таблице
    schema_sql_migrations и не позволяет незаметно изменить уже применённый файл.

.EXAMPLE
    .\scripts\apply_sql_migrations.ps1 -DbName hotel_db -DryRun

.EXAMPLE
    .\scripts\apply_sql_migrations.ps1 -DbName hotel_db
#>
[CmdletBinding()]
param(
    [string]$DbName = 'hotel_db',
    [string]$DbHost = 'localhost',
    [int]$Port = 5432,
    [string]$DbUser = 'postgres',
    [string]$MigrationsDir = (Join-Path $PSScriptRoot '..\db\migrations'),
    [string]$PsqlPath = '',
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

function Resolve-Psql {
    param([string]$Explicit)

    if ($Explicit) {
        if (-not (Test-Path $Explicit)) { throw "psql не найден по пути: $Explicit" }
        return $Explicit
    }

    $fromPath = Get-Command psql -ErrorAction SilentlyContinue
    if ($fromPath) { return $fromPath.Source }

    $candidates = @()
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, 'E:\Programms')) {
        if ($root -and (Test-Path $root)) {
            $candidates += Get-ChildItem -Path $root -Filter psql.exe -Recurse -Depth 4 -ErrorAction SilentlyContinue
        }
    }
    if ($candidates.Count -gt 0) {
        return ($candidates | Sort-Object FullName -Descending | Select-Object -First 1).FullName
    }

    throw 'psql не найден. Укажите путь явно: -PsqlPath "C:\...\bin\psql.exe"'
}

function Invoke-Psql {
    param(
        [string]$Psql,
        [string[]]$PsqlArgs
    )
    # -w запрещает интерактивный запрос пароля: скрипт должен падать, а не зависать.
    # stderr (сообщения NOTICE/INFO) не должен трактоваться как ошибка PowerShell:
    # решение принимается только по коду возврата psql.
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & $Psql -w -h $DbHost -p $Port -U $DbUser -d $DbName @PsqlArgs 2>&1
        $code = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previous
    }

    if ($code -ne 0) {
        $message = ($output | ForEach-Object { "$_" }) -join "`n"
        throw "psql завершился с кодом $code`n$message"
    }
    return $output
}

$psql = Resolve-Psql -Explicit $PsqlPath
$dir  = (Resolve-Path $MigrationsDir).Path

Write-Host "psql:        $psql"
Write-Host "database:    $DbName @ $DbHost`:$Port (user: $DbUser)"
Write-Host "migrations:  $dir"
if ($DryRun) { Write-Host 'режим:       DryRun (ничего не применяется)' -ForegroundColor Yellow }

$files = Get-ChildItem -Path $dir -Filter '*.sql' -File | Sort-Object Name
if ($files.Count -eq 0) {
    Write-Host 'SQL-миграций нет — нечего применять.'
    return
}

$applied = @{}
if (-not $DryRun) {
    Invoke-Psql -Psql $psql -PsqlArgs @(
        '-q', '-c',
        "set client_min_messages to warning;
         create table if not exists schema_sql_migrations (
             filename   text primary key,
             checksum   text not null,
             applied_at timestamptz not null default now()
         );"
    ) | Out-Null

    $appliedRows = Invoke-Psql -Psql $psql -PsqlArgs @(
        '-t', '-A', '-F', '|', '-c',
        'select filename, checksum from schema_sql_migrations;'
    ) | Where-Object { $_ -and $_.Trim() }

    foreach ($row in $appliedRows) {
        $parts = $row.Split('|')
        if ($parts.Count -ge 2) { $applied[$parts[0]] = $parts[1] }
    }
}

$appliedCount = 0
$skippedCount = 0

foreach ($file in $files) {
    $name = $file.Name
    $checksum = (Get-FileHash -Path $file.FullName -Algorithm SHA256).Hash.ToLower()

    if ($applied.ContainsKey($name)) {
        if ($applied[$name] -eq $checksum) {
            Write-Host "  = $name  (уже применена)" -ForegroundColor DarkGray
            $skippedCount++
            continue
        }
        throw "Файл '$name' уже применён с другой контрольной суммой. " +
              'Правка применённой миграции недопустима — создайте новую.'
    }

    if ($DryRun) {
        Write-Host "  + $name  (будет применена)" -ForegroundColor Cyan
        continue
    }

    Write-Host "  + $name" -ForegroundColor Green
    Invoke-Psql -Psql $psql -PsqlArgs @('-v', 'ON_ERROR_STOP=1', '-1', '-f', $file.FullName) | Out-Null
    $safeName = $name.Replace("'", "''")
    Invoke-Psql -Psql $psql -PsqlArgs @(
        '-q', '-c',
        "insert into schema_sql_migrations (filename, checksum) values ('$safeName', '$checksum');"
    ) | Out-Null
    $appliedCount++
}

Write-Host ''
if ($DryRun) {
    Write-Host "Готово к применению: $($files.Count - $skippedCount), уже применено: $skippedCount."
} else {
    Write-Host "Применено: $appliedCount, пропущено: $skippedCount."
}
