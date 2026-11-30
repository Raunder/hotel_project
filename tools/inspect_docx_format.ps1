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

    Write-Host '=== parts ==='
    $zip.Entries | ForEach-Object { Write-Host ("  {0} ({1} bytes)" -f $_.FullName, $_.Length) }

    $styles = Get-Part 'word/styles.xml'
    if ($styles) {
        $st = [xml]$styles
        Write-Host '=== docDefaults rPr ==='
        $dd = $st.SelectSingleNode("//*[local-name()='docDefaults']//*[local-name()='rPr']")
        if ($dd) { Write-Host $dd.OuterXml }
        Write-Host '=== docDefaults pPr ==='
        $pd = $st.SelectSingleNode("//*[local-name()='docDefaults']//*[local-name()='pPr']")
        if ($pd) { Write-Host $pd.OuterXml }
        Write-Host '=== defined styles (id -> name, type) ==='
        foreach ($s in $st.SelectNodes("//*[local-name()='style']")) {
            $id = $s.GetAttribute('w:styleId', $W)
            $type = $s.GetAttribute('w:type', $W)
            $nm = $s.SelectSingleNode("*[local-name()='name']")
            $name = if ($nm) { $nm.GetAttribute('w:val', $W) } else { '' }
            $outline = $s.SelectSingleNode("*[local-name()='pPr']/*[local-name()='outlineLvl']")
            $olv = if ($outline) { $outline.GetAttribute('w:val', $W) } else { '' }
            Write-Host ("  {0} | {1} | {2} | outline={3}" -f $id, $name, $type, $olv)
        }
    }

    $doc = [xml](Get-Part 'word/document.xml')
    $body = $doc.SelectSingleNode("//*[local-name()='body']")
    Write-Host '=== first 12 paragraph pPr / first run rPr ==='
    $n = 0
    foreach ($p in $body.SelectNodes("*[local-name()='p']")) {
        $n++
        if ($n -gt 12) { break }
        $pPr = $p.SelectSingleNode("*[local-name()='pPr']")
        $r = $p.SelectSingleNode(".//*[local-name()='r']")
        $rPr = if ($r) { $r.SelectSingleNode("*[local-name()='rPr']") } else { $null }
        $txt = ($p.SelectNodes(".//*[local-name()='t']") | ForEach-Object { $_.InnerText }) -join ''
        if ($txt.Length -gt 45) { $txt = $txt.Substring(0, 45) + '...' }
        Write-Host ("[{0}] '{1}'" -f $n, $txt)
        Write-Host ("    pPr: {0}" -f $(if ($pPr) { $pPr.OuterXml } else { '<none>' }))
        Write-Host ("    rPr: {0}" -f $(if ($rPr) { $rPr.OuterXml } else { '<none>' }))
    }

    Write-Host '=== sectPr ==='
    $sect = $doc.SelectSingleNode("//*[local-name()='sectPr']")
    if ($sect) { Write-Host $sect.OuterXml }

    $numbering = Get-Part 'word/numbering.xml'
    if ($numbering) {
        $nm = [xml]$numbering
        Write-Host '=== abstractNum count / num count ==='
        Write-Host ("abstractNum: {0}, num: {1}" -f $nm.SelectNodes("//*[local-name()='abstractNum']").Count, $nm.SelectNodes("//*[local-name()='num']").Count)
        Write-Host '=== first abstractNum lvl0 ==='
        $lvl = $nm.SelectSingleNode("//*[local-name()='abstractNum']/*[local-name()='lvl']")
        if ($lvl) { Write-Host $lvl.OuterXml }
    }
    else { Write-Host '=== no numbering.xml ===' }
}
finally { $zip.Dispose() }
