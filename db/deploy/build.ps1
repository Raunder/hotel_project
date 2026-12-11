#Requires -Version 5.1
<#
.SYNOPSIS
    Пересобирает SQL-файлы полного развёртывания базы.

.DESCRIPTION
    Собирает три файла в текущем каталоге:
      01_schema.txt      — схема + служебные данные Django + роли;
      02_demo_data.txt   — демонстрационные данные (10 260 броней);
      hotel_db_full.txt  — всё вместе, для развёртывания одной командой.

    Запускать после изменения схемы (новых миграций), чтобы файлы не отставали.

.EXAMPLE
    .\db\deploy\build.ps1
#>
[CmdletBinding()]
param(
    [string]$DbName = 'hotel_db',
    [string]$DbHost = 'localhost',
    [int]$Port = 5432,
    [string]$DbUser = 'postgres',
    [string]$PgBin = ''
)

$ErrorActionPreference = 'Continue'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$outDir = $PSScriptRoot

function Resolve-PgTool {
    param([string]$Name, [string]$Explicit)

    if ($Explicit) {
        $path = Join-Path $Explicit "$Name.exe"
        if (Test-Path $path) { return $path }
        throw "Не найден $Name.exe в каталоге: $Explicit"
    }
    $fromPath = Get-Command "$Name.exe" -ErrorAction SilentlyContinue
    if ($fromPath) { return $fromPath.Source }
    foreach ($rootDir in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, 'E:\Programms')) {
        if ($rootDir -and (Test-Path $rootDir)) {
            $found = Get-ChildItem -Path $rootDir -Filter "$Name.exe" -Recurse -Depth 4 -ErrorAction SilentlyContinue |
                Sort-Object FullName -Descending | Select-Object -First 1
            if ($found) { return $found.FullName }
        }
    }
    throw "$Name.exe не найден. Укажите каталог через -PgBin."
}

$pgDump = Resolve-PgTool -Name 'pg_dump' -Explicit $PgBin

$schemaTmp = Join-Path $env:TEMP 'deploy_schema.sql'
$metaTmp = Join-Path $env:TEMP 'deploy_meta.sql'

& $pgDump -w -h $DbHost -p $Port -U $DbUser --schema-only --no-owner --no-privileges `
    --exclude-table=schema_sql_migrations -f $schemaTmp $DbName 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'pg_dump схемы завершился ошибкой' }

& $pgDump -w -h $DbHost -p $Port -U $DbUser --data-only --inserts --no-owner `
    --table=django_content_type --table=auth_permission --table=django_migrations `
    -f $metaTmp $DbName 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'pg_dump служебных данных завершился ошибкой' }

# psql-метакоманды (\restrict) не понимает Query Tool в pgAdmin
function Read-Cleaned([string]$path) {
    (Get-Content $path -Encoding utf8 | Where-Object { $_ -notmatch '^\s*\\' }) -join "`r`n"
}

$schema = Read-Cleaned $schemaTmp
$meta = Read-Cleaned $metaTmp
$roles = Get-Content (Join-Path $root 'db\migrations\006_roles.sql') -Raw -Encoding utf8
$reset = Get-Content (Join-Path $root 'db\dml\00_reset_demo.sql') -Raw -Encoding utf8
$generate = Get-Content (Join-Path $root 'db\dml\01_generate_data.sql') -Raw -Encoding utf8

$headerSchema = @'
-- ============================================================================
--  Развёртывание структуры базы: ПО для поддержки процессов бронирования
--
--  Состав:
--    1. Схема: таблицы, ограничения, индексы, функции, процедуры, триггеры,
--       представления.
--    2. Служебные данные Django: типы контента, права, журнал миграций —
--       после развёртывания приложение считает миграции применёнными.
--    3. Роли СУБД и права.
--
--  ВАЖНО: скрипт рассчитан на ПУСТУЮ базу.
--
--  Способ 1 — pgAdmin: создайте пустую базу, откройте Query Tool,
--  подключитесь к ней, откройте этот файл и выполните целиком (F5).
--
--  Способ 2 — psql:
--    createdb -U postgres hotel_db
--    psql -U postgres -d hotel_db -f db/deploy/01_schema.txt
--
--  Демонстрационные данные подключаются отдельным файлом 02_demo_data.txt
--  или сразу — файлом hotel_db_full.txt.
--
--  Ожидаемый результат: 21 таблица, 9 представлений, 4 триггера,
--  12 функций, 1 процедура, 3 роли.
-- ============================================================================

'@

$headerData = @'
-- ============================================================================
--  Демонстрационные данные: 200 клиентов, 60 номеров, 10 260 броней
--
--  Требует, чтобы схема уже была развёрнута (01_schema.txt или полный файл).
--  Скрипт идемпотентен: сначала удаляет прежние демо-данные, затем создаёт их.
--
--  psql -U postgres -d hotel_db -f db/deploy/02_demo_data.txt
--  В pgAdmin: откройте Query Tool и выполните файл целиком.
-- ============================================================================

'@

$headerFull = @'
-- ============================================================================
--  Полное развёртывание базы данных: ПО для поддержки процессов бронирования
--
--  Состав:
--    1. Схема: таблицы, ограничения, индексы, функции, процедуры, триггеры,
--       представления.
--    2. Служебные данные Django: типы контента, права, журнал миграций.
--    3. Роли СУБД и права.
--    4. Демонстрационные данные: 10 260 броней.
--
--  ВАЖНО: скрипт рассчитан на ПУСТУЮ базу.
--
--  Способ 1 — pgAdmin: создайте пустую базу (например, hotel_db), откройте
--  Query Tool, подключитесь к ней, откройте этот файл и выполните целиком (F5).
--
--  Способ 2 — psql:
--    createdb -U postgres hotel_db
--    psql -U postgres -d hotel_db -f db/deploy/hotel_db_full.txt
--
--  Результат: 21 таблица, 9 представлений, 4 триггера, 12 функций,
--  1 процедура, 3 роли, 10 260 броней.
-- ============================================================================

'@

$metaBlock = @'

-- ============================================================================
--  2. СЛУЖЕБНЫЕ ДАННЫЕ DJANGO
-- ============================================================================
SET search_path = public;

'@ + $meta

$rolesBlock = @'

-- ============================================================================
--  3. РОЛИ СУБД И ПРАВА  (db/migrations/006_roles.sql)
-- ============================================================================
SET search_path = public;

'@ + $roles

$dataBlock = @'

-- ============================================================================
--  ДЕМОНСТРАЦИОННЫЕ ДАННЫЕ  (db/dml/)
-- ============================================================================
SET search_path = public;

'@ + $reset + "`r`n" + $generate

$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText((Join-Path $outDir '01_schema.txt'), $headerSchema + $schema + $metaBlock + $rolesBlock, $utf8)
[System.IO.File]::WriteAllText((Join-Path $outDir '02_demo_data.txt'), $headerData + $dataBlock, $utf8)
[System.IO.File]::WriteAllText((Join-Path $outDir 'hotel_db_full.txt'), $headerFull + $schema + $metaBlock + $rolesBlock + $dataBlock, $utf8)

Remove-Item $schemaTmp, $metaTmp -Force -ErrorAction SilentlyContinue
Get-ChildItem $outDir -Filter '*.txt' | Select-Object Name, @{n = 'KB'; e = { [math]::Round($_.Length / 1KB, 1) } }
