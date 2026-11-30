param(
    [Parameter(Mandatory = $true)][string]$Path,
    [string]$Out = ''
)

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

    $docXml = Get-Part 'word/document.xml'
    $stylesXml = Get-Part 'word/styles.xml'
    if (-not $docXml) { throw "word/document.xml not found in $resolved" }

    $W = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'

    # styleId -> human readable style name
    $styleNames = @{}
    if ($stylesXml) {
        $st = [xml]$stylesXml
        foreach ($s in $st.SelectNodes("//*[local-name()='style']")) {
            $id = $s.GetAttribute('w:styleId', $W)
            $nm = $s.SelectSingleNode("*[local-name()='name']")
            if ($id) {
                $styleNames[$id] = if ($nm) { $nm.GetAttribute('w:val', $W) } else { $id }
            }
        }
    }

    $doc = [xml]$docXml
    $body = $doc.SelectSingleNode("//*[local-name()='body']")
    $lines = New-Object System.Collections.Generic.List[string]
    $i = 0

    function Get-ParaText($p) {
        $sb = New-Object System.Text.StringBuilder
        foreach ($node in $p.SelectNodes(".//*[local-name()='t' or local-name()='tab' or local-name()='br']")) {
            switch ($node.LocalName) {
                't'    { [void]$sb.Append($node.InnerText) }
                'tab'  { [void]$sb.Append("`t") }
                'br'   { [void]$sb.Append(' ') }
            }
        }
        return $sb.ToString()
    }

    foreach ($node in $body.ChildNodes) {
        if ($node.LocalName -eq 'p') {
            $i++
            $styleId = ''
            $ps = $node.SelectSingleNode("*[local-name()='pPr']/*[local-name()='pStyle']")
            if ($ps) { $styleId = $ps.GetAttribute('w:val', $W) }
            $styleName = if ($styleId -and $styleNames.ContainsKey($styleId)) { $styleNames[$styleId] } else { $styleId }
            $numPr = $node.SelectSingleNode("*[local-name()='pPr']/*[local-name()='numPr']")
            $listMark = if ($numPr) { '[list] ' } else { '' }
            $text = Get-ParaText $node
            $lines.Add(("[{0}] <{1}> {2}{3}" -f $i, $styleName, $listMark, $text))
        }
        elseif ($node.LocalName -eq 'tbl') {
            $i++
            $lines.Add(("[{0}] <TABLE>" -f $i))
            $r = 0
            foreach ($tr in $node.SelectNodes("*[local-name()='tr']")) {
                $r++
                $cells = @()
                foreach ($tc in $tr.SelectNodes("*[local-name()='tc']")) {
                    $cellText = @()
                    foreach ($p in $tc.SelectNodes(".//*[local-name()='p']")) {
                        $t = Get-ParaText $p
                        if ($t.Trim()) { $cellText += $t.Trim() }
                    }
                    $cells += ($cellText -join ' / ')
                }
                $lines.Add(("   row {0}: | {1} |" -f $r, ($cells -join ' | ')))
            }
            $lines.Add("</TABLE>")
        }
    }

    $result = $lines -join "`r`n"
    if ($Out) {
        Set-Content -Path $Out -Value $result -Encoding utf8
        Write-Host "Wrote $($lines.Count) blocks to $Out"
    } else {
        $result
    }
}
finally {
    $zip.Dispose()
}
