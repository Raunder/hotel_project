#Requires -Version 5.1
<#
.SYNOPSIS
    Создаёт резервную копию базы в пользовательском формате pg_dump (-Fc).

.EXAMPLE
    .\db\backup\backup.ps1
    .\db\backup\backup.ps1 -DbName hotel_db -OutDir D:\backups
#>
[CmdletBinding()]
param(
    [string]$DbName = 'hotel_db',
    [string]$OutDir = (Join-Path $PSScriptRoot 'dumps'),
    [string]$DbHost = 'localhost',
    [int]$Port = 5432,
    [string]$DbUser = 'postgres',
    [string]$PgBin = ''
)

$ErrorActionPreference = 'Stop'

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

$dump = Resolve-PgTool -Name 'pg_dump' -Explicit $PgBin

if (-not (Test-Path $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$file = Join-Path $OutDir ("{0}-{1}.dump" -f $DbName, $stamp)

Write-Host "pg_dump:  $dump"
Write-Host "database: $DbName @ $DbHost`:$Port (user: $DbUser)"
Write-Host "backup:   $file"

$output = & $dump -w -h $DbHost -p $Port -U $DbUser -Fc -f $file $DbName 2>&1
if ($LASTEXITCODE -ne 0) {
    throw "pg_dump завершился с кодом $LASTEXITCODE`n$($output -join "`n")"
}

$size = (Get-Item $file).Length
Write-Host ("готово: {0:N0} байт" -f $size)
Write-Output $file
