# Check whether listing 31491 is gone from the public market, and list main's own listings.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
function Call([string]$ck, [string]$path, [string]$json) {
  $f = "$env:TEMP\jl_m_$([Guid]::NewGuid().ToString('N')).json"
  Set-Content -LiteralPath $f -Value $json -Encoding ascii -NoNewline
  $a = @('-s', '-w', '|%{http_code}', '-X', 'POST', "$Base$path", '-H', "Cookie: $ck", '-H', 'x-arcadia-lang: en', '-H', 'Content-Type: application/json', '--data-binary', "@$f", '--max-time', '60')
  $raw = & curl.exe @a
  Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  if ($i -lt 0) { return @{ code = '000'; raw = $txt } }
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
$accs = Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json
$main = $accs | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $main.email $main.password
if (-not $ck) { "signin failed: $script:SignInError"; exit 1 }
$raw = & curl.exe -s "$Base/api/market?tab=all&page=1" -H "Cookie: $ck" -H 'x-arcadia-lang: en' --max-time 60
$r = @{ code = '200'; raw = ($raw -join '') }
if ($r.raw -match '"error"') { $r.code = 'err' }
"code=$($r.code) len=$($r.raw.Length)"
if ($r.code -ne '200') { $r.raw.Substring(0, [Math]::Min(300, $r.raw.Length)); exit 1 }
$m = $r.raw | ConvertFrom-Json
"keys: " + ($m.PSObject.Properties.Name -join ', ')
$all = @()
foreach ($p in $m.PSObject.Properties) { if ($p.Value -is [System.Array]) { $all += $p.Value } }
"rows: $($all.Count)"
"31491: " + ((@($all | Where-Object { [int]$_.id -eq 31491 } | ForEach-Object { "$($_.status) $($_.currency) $($_.price) c$($_.creature.id) seller=$($_.seller.nickname)" }) -join ' | '))
if (-not @($all | Where-Object { [int]$_.id -eq 31491 })) { "31491 NOT in market listing => taken/closed" }
"mine: " + ((@($m.mine) | ForEach-Object { "$($_.id):$($_.status):$($_.price):c$($_.creature.id)" }) -join ' ')
