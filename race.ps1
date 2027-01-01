param([string]$path, [string]$body, [int]$n = 6, [int]$tries = 6)
$dir = "$PSScriptRoot"
$val = (Get-Content "$dir\arcadia_cookie.txt" -Raw).Trim()
$tab = (Get-Content "$dir\tab.txt" -Raw).Trim()
$u = "https://arcadia.idles.online"
Set-Content -Path "$dir\_t.json" -Value "{`"tab`":`"$tab`"}" -Encoding ascii -NoNewline
Set-Content -Path "$dir\_rb.json" -Value $body -Encoding ascii -NoNewline
$urls = @(); for ($i=0; $i -lt $n; $i++) { $urls += "$u$path" }
for ($t=1; $t -le $tries; $t++) {
  $c = & curl.exe -s -o NUL -w "%{http_code}" -X POST "$u/api/claim" -H "Cookie: $val" -H "Content-Type: application/json" --data-binary "@$dir\_t.json" --max-time 30
  if ($c -ne "200") { Start-Sleep -Milliseconds 300; continue }
  $o = & curl.exe -s -Z -X POST @urls -H "Cookie: $val" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$dir\_rb.json" --max-time 30
  $txt = ($o -join "`n")
  $bt = ([regex]::Matches($txt, 'bad_tab')).Count
  $ok = $n - $bt
  Write-Output "try$t claim=$c ok=$ok/$n"
  if ($ok -gt 0) { break }
  Start-Sleep -Milliseconds 500
}
$o | ForEach-Object { if ($_ -match '"error":"([a-z_]+)"') { "err=" + $Matches[1] } elseif ($_ -match '"result":(\{[^{}]*\}|"[^"]*"|\d+)') { "result=" + $Matches[1] } else { "len=" + $_.Length } }
