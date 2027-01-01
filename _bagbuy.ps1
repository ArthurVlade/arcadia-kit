# Alt: buy nest upgrades to fit the incoming creature, then buy the listing.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$f = "$env:TEMP\jl_bagsale.json"
function Call([string]$ck, [string]$method, [string]$path, [string]$json) {
  $a = @('-s', '-w', '|%{http_code}', '-X', $method, "$Base$path", '-H', "Cookie: $ck", '-H', 'x-arcadia-lang: en')
  if ($json) { Set-Content -LiteralPath $f -Value $json -Encoding ascii -NoNewline; $a += @('-H', 'Content-Type: application/json', '--data-binary', "@$f") }
  $raw = & curl.exe @a --max-time 60
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
function ErrOf($r) { if ($r.raw -match '"error":"([a-z_]+)"') { return "$($r.code) $($Matches[1])" } elseif ($r.code -eq '200') { return '200 ok' } else { return $r.code + ' ' + $r.raw.Substring(0, [Math]::Min(140, $r.raw.Length)) } }
$LID = 31491

$accs = Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json
$alt = $accs | Where-Object { $_.email -like 'Vlaxis1*' } | Select-Object -First 1
$ckA = Sign-In $alt.email $alt.password
if (-not $ckA) { "alt signin failed: $script:SignInError"; exit 1 }
$tA = New-TabToken
$r = Call $ckA 'POST' '/api/claim' ('{"tab":"' + $tA + '"}')
if ($r.code -ne '200') { "claim " + (ErrOf $r); exit 1 }
$s = ($r.raw | ConvertFrom-Json).save
"alt: cre=$($s.creatures.Count) coins=$($s.coins) ex=$($s.ex) nest=$($s.upgrades.nest)"
$capNow = 50 + 10 * [int]$s.upgrades.nest + 0
$need = [int]$s.creatures.Count + 1
$buy = 0
while ($capNow -lt $need) {
  $cur = [int]$s.upgrades.nest
  $cost = 50 * ($cur + 1)
  if ([int64]$s.coins -lt $cost) { "not enough coins for nest $($cur+1) ($cost)"; break }
  $rr = Call $ckA 'POST' '/api/act' ('{"tab":"' + $tA + '","action":{"type":"upgrade","id":"nest"}}')
  "nest $($cur+1) ($cost coins) -> " + (ErrOf $rr)
  if ($rr.code -ne '200') { break }
  $s = ($rr.raw | ConvertFrom-Json).save
  $capNow = 50 + 10 * [int]$s.upgrades.nest
  $buy++
  Start-Sleep -Milliseconds 400
}
if ($capNow -ge $need) {
  "bag now $capNow slots for $($s.creatures.Count) creatures; buying listing $LID"
  $rr = Call $ckA 'POST' '/api/market/buy' ('{"tab":"' + $tA + '","listing":' + $LID + '}')
  "buy -> " + (ErrOf $rr)
  if ($rr.code -eq '200') {
    $b = ($rr.raw | ConvertFrom-Json).save
    $new = $b.creatures | Sort-Object { [int]$_.id } | Select-Object -Last 1
    "alt after: cre=$($b.creatures.Count) ex=$($b.ex) crystals=$($b.crystals) newest=#$($new.id) $($new.name) boughtAt=$($new.boughtAt)"
  }
}
