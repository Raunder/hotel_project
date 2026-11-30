param([Parameter(Mandatory = $true)][string]$Path)

Add-Type -AssemblyName System.IO.Compression.FileSystem
$resolved = (Resolve-Path $Path).Path
$zip = [System.IO.Compression.ZipFile]::OpenRead($resolved)
try {
    function Get-Part([string]$name) {
        $entry = $zip.Entries | Where-Object { $_.FullName -eq $name }
        if (-not $entry) { return $null }
        $sr = New-Object System.IO.StreamReader($entry.Open())
        try { return $sr.ReadToEnd() } finally { $sr.Dispose() }
    }
    $W = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'

    $theme = [xml](Get-Part 'word/theme/theme1.xml')
    $minor = $theme.SelectSingleNode("//*[local-name()='minorFont']/*[local-name()='latin']")
    $major = $theme.SelectSingleNode("//*[local-name()='majorFont']/*[local-name()='latin']")
    Write-Host ("theme minor latin : {0}" -f $minor.GetAttribute('typeface'))
    Write-Host ("theme major latin : {0}" -f $major.GetAttribute('typeface'))

    $styles = [xml](Get-Part 'word/styles.xml')
    foreach ($id in @('1', '2', '3', 'Normal')) {
        $s = $styles.SelectSingleNode("//*[local-name()='style'][@*[local-name()='styleId']='$id']")
        if ($s) {
            $nm = $s.SelectSingleNode("*[local-name()='name']")
            Write-Host ("--- styleId '{0}' name='{1}' type='{2}'" -f $id, $nm.GetAttribute('w:val', $W), $s.GetAttribute('w:type', $W))
            Write-Host $s.OuterXml
        }
        else { Write-Host ("--- styleId '{0}' NOT FOUND" -f $id) }
    }

    $doc = [xml](Get-Part 'word/document.xml')
    $body = $doc.SelectSingleNode("//*[local-name()='body']")
    $jc = @{}
    foreach ($p in $body.SelectNodes("*[local-name()='p']")) {
        $j = $p.SelectSingleNode("*[local-name()='pPr']/*[local-name()='jc']")
        $key = if ($j) { $j.GetAttribute('w:val', $W) } else { '(none)' }
        if ($jc.ContainsKey($key)) { $jc[$key]++ } else { $jc[$key] = 1 }
    }
    Write-Host '=== paragraph alignment distribution ==='
    $jc.GetEnumerator() | ForEach-Object { Write-Host ("  {0}: {1}" -f $_.Key, $_.Value) }

    Write-Host '=== numbering: which numId used in document ==='
    $used = @{}
    foreach ($np in $body.SelectNodes(".//*[local-name()='numPr']")) {
        $nid = $np.SelectSingleNode("*[local-name()='numId']")
        $lvl = $np.SelectSingleNode("*[local-name()='ilvl']")
        $k = 'numId=' + $nid.GetAttribute('w:val', $W) + ' ilvl=' + $lvl.GetAttribute('w:val', $W)
        if ($used.ContainsKey($k)) { $used[$k]++ } else { $used[$k] = 1 }
    }
    $used.GetEnumerator() | ForEach-Object { Write-Host ("  {0} -> {1} paragraphs" -f $_.Key, $_.Value) }
}
finally { $zip.Dispose() }
