# Single-tab, sequential price/shape edge probe; no other tab on the account meanwhile.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$acc = (Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json) | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $acc.email $acc.password
if (-not $ck) { "signin failed: $($script:SignInError)"; exit 1 }
$t = New-TabToken
$f = "$env:TEMP\jl_list4.json"
function PostJ($path, [string]$rawJson) {
  Set-Content -LiteralPath $f -Value $rawJson -Encoding ascii -NoNewline
  $raw = & curl.exe -s -w "|%{http_code}" -X POST "$Base$path" -H "Cookie: $ck" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$f" --max-time 60
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
function GetJ($path) {
  $raw = & curl.exe -s -w "|%{http_code}" "$Base$path" -H "Cookie: $ck" -H "x-arcadia-lang: en" --max-time 60
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
function Err($r) {
  if ($r.raw -match '"error":"([a-z_]+)"') { return "$($r.code) $($Matches[1])" }
  if ($r.code -eq '200') { return '200 ok' }
  return "$($r.code) raw:" + $r.raw.Substring(0, [Math]::Min(200, $r.raw.Length))
}
$script:tab = $t
$null = PostJ '/api/claim' ('{"tab":"' + $t + '"}')
$mk = (GetJ "/api/market?tab=$t").raw | ConvertFrom-Json
$script:s = $mk.save
if (-not $script:s.creatures) { "save has no creatures in market GET; keys: " + (@($mk.PSObject.Properties.Name) -join ',') }
function Act($m) { return @($m.mine | Where-Object { $_.status -eq 'active' }) }
function Show { $m = (GetJ "/api/market?tab=$tab").raw | ConvertFrom-Json; return ((Act $m | ForEach-Object { "$($_.id):$($_.currency):$($_.price):c$($_.creature.id)" }) -join ' ') }
function GetSave { $r = PostJ '/api/claim' ('{"tab":"' + $tab + '"}'); $o = $r.raw | ConvertFrom-Json; $script:s = $o.save; return $o }
function FreeCand {
  $m = (GetJ "/api/market?tab=$tab").raw | ConvertFrom-Json
  $listed = @(Act $m | ForEach-Object { [int]$_.creature.id })
  $c = $script:s.creatures | Where-Object { -not $_.locked -and ($script:s.squad -notcontains [int]$_.id) -and ($listed -notcontains [int]$_.id) -and -not $_.boughtAt } | Sort-Object { [int]$_.rank }, { [int]$_.stage } | Select-Object -First 1
  return $c
}
"start: " + (Show)
"claim echo keys: " + ((& { $r = PostJ '/api/claim' ('{"tab":"' + $t + '"}'); $o = $r.raw | ConvertFrom-Json; @($o.PSObject.Properties.Name) }) -join ',')

# 1. expiry of a max-price listing
$cand = FreeCand
$cid = [int]$cand.id; $min = [int64](1000 * [Math]::Pow($cand.rank + 1, 2) * $cand.stage)
"cand=#$cid $($cand.name) r$($cand.rank) s$($cand.stage) min=$min"
$r = PostJ '/api/market/list' ('{"tab":"' + $t + '","id":' + $cid + ',"currency":"ether","price":1000000000}')
"list max 1e9 -> " + (Err $r)
$mk = (GetJ "/api/market?tab=$t").raw | ConvertFrom-Json
$m = Act $mk | Where-Object { [int]$_.creature.id -eq $cid } | Select-Object -First 1
if ($m) {
  "  listing $($m.id) expiresIn=" + [Math]::Round(([long]$m.expiresAt - [long]$mk.now) / 3600000, 2) + 'h; row: ' + ($m | ConvertTo-Json -Depth 3 -Compress)
  $rr = PostJ '/api/market/cancel' ('{"tab":"' + $t + '","listing":' + $m.id + '}')
  "  cancel -> " + (Err $rr)
  $script:s = ($rr.raw | ConvertFrom-Json).save
}
"after max: " + (Show)
"free slots: " + (5 - (Act ((GetJ "/api/market?tab=$t").raw | ConvertFrom-Json)).Count)
