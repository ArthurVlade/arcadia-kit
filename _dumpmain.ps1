# Dump main's full claim echo: top-level keys, save currency/offers, whole market block.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
function Call([string]$ck, [string]$path, [string]$json) {
  $f = "$env:TEMP\jl_d_$([Guid]::NewGuid().ToString('N')).json"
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
$r = Call $ck '/api/claim' ('{"tab":"' + (New-TabToken) + '"}')
if ($r.code -ne '200') { "claim -> $($r.code) $($r.raw)"; exit 1 }
Set-Content -LiteralPath "$PSScriptRoot\_main_claim.json" -Value $r.raw -Encoding utf8
$o = $r.raw | ConvertFrom-Json
"top keys: " + ($o.PSObject.Properties.Name -join ', ')
$s = $o.save
"save: ex=$($s.ex) coins=$($s.coins) crystals=$($s.crystals)"
"upgrades: " + ($s.upgrades | ConvertTo-Json -Compress -Depth 3)
"carry: " + ($s.carry | ConvertTo-Json -Compress -Depth 3)
if ($o.PSObject.Properties.Name -contains 'market') {
  "market keys: " + ($o.market.PSObject.Properties.Name -join ', ')
  "market raw: " + (($o.market | ConvertTo-Json -Compress -Depth 6) -replace '\s+',' ').Substring(0, [Math]::Min(900, ($o.market | ConvertTo-Json -Compress -Depth 6).Length))
} else { "no market key" }
"offers: " + (($s.offers | ConvertTo-Json -Compress -Depth 5))
