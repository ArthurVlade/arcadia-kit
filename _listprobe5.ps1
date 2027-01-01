# Single-tab probe: cap hit, price edges, payload shape. One claim echo per step.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$acc = (Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json) | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $acc.email $acc.password
if (-not $ck) { "signin failed: $($script:SignInError)"; exit 1 }
$t = New-TabToken
$script:tab = $t
$f = "$env:TEMP\jl_list5.json"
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
  return "$($r.code) raw:" + $r.raw.Substring(0, [Math]::Min(160, $r.raw.Length))
}
function SaveOf($r) { if ($r.raw -match '"save":') { try { return ($r.raw | ConvertFrom-Json).save } catch {} } return $null }
function Act($m) { return @($m.mine | Where-Object { $_.status -eq 'active' }) }
function Mk { return ((GetJ "/api/market?tab=$tab").raw | ConvertFrom-Json) }
function Show { return ((Act (Mk) | ForEach-Object { "$($_.id):$($_.currency):$($_.price):c$($_.creature.id)" }) -join ' ') }

$r = PostJ '/api/claim' ('{"tab":"' + $t + '"}')
$script:s = SaveOf $r
"claim=$($r.code) cre=$($script:s.creatures.Count) active: " + (Show)
"claim echo top keys: " + (($r.raw | ConvertFrom-Json).PSObject.Properties.Name -join ',')

function FreeCand {
  $m = Mk
  $listed = @(Act $m | ForEach-Object { [int]$_.creature.id })
  return $script:s.creatures | Where-Object { -not $_.locked -and ($script:s.squad -notcontains [int]$_.id) -and ($listed -notcontains [int]$_.id) -and -not $_.boughtAt } | Sort-Object { [int]$_.rank }, { [int]$_.stage } | Select-Object -First 1
}
function Refresh { $script:s = SaveOf (PostJ '/api/claim' ('{"tab":"' + $tab + '"}')) }

# --- fill to cap and test cap error code, then cancel one ---
$c = FreeCand; "cand1=#$($c.id) $($c.name) r$($c.rank) s$($c.stage)"
$min = [int64](1000 * [Math]::Pow($c.rank + 1, 2) * $c.stage)
$r = PostJ '/api/market/list' ('{"tab":"' + $t + '","id":' + [int]$c.id + ',"currency":"ether","price":' + $min + '}')
"fill to 5 -> " + (Err $r)
"active now: " + (Show)
$r2 = PostJ '/api/market/list' ('{"tab":"' + $t + '","id":' + [int]$c.id + ',"currency":"ether","price":' + $min + '}')
"6th (same creature, cap full) -> " + (Err $r2)
$mk = Mk
$mine = Act $mk | Where-Object { $_.price -ne '1000000000' } | Sort-Object { [int64]$_.price } | Select-Object -First 1
if ($mine) { $rr = PostJ '/api/market/cancel' ('{"tab":"' + $t + '","listing":' + $mine.id + '}'); "cancel $($mine.id) -> " + (Err $rr); $script:s = SaveOf $rr }
"active after cancel: " + (Show)

# --- price edges on a fresh free creature each time ---
Refresh
foreach ($p in @(@('min-1', '$($min-1)'), @('min+0.5', '"' + $min + '.5"'), @('max 1e9', '1000000000'), @('max+1', '1000000001'), @('neg', '-5'), @('zero', '0'), @('string', '"' + $min + '"'), @('bool', 'true'), @('null', 'null'), @('float ok', "$min" + '.0'))) {
  $c = FreeCand
  if (-not $c) { Refresh; $c = FreeCand }
  if (-not $c) { "no candidate"; break }
  $cid = [int]$c.id
  $min = [int64](1000 * [Math]::Pow($c.rank + 1, 2) * $c.stage)
  $priceJson = Invoke-Expression ('"' + $p[1] + '"')
  $b = '{"tab":"' + $t + '","id":' + $cid + ',"currency":"ether","price":' + $priceJson + '}'
  $r = PostJ '/api/market/list' $b
  "{0,-10} -> {1}" -f $p[0], (Err $r)
  if ($r.code -eq '200' -or $r.code -eq '422') {
    $mk = Mk
    $m = Act $mk | Where-Object { [int]$_.creature.id -eq $cid } | Select-Object -First 1
    if ($m) { $rr = PostJ '/api/market/cancel' ('{"tab":"' + $t + '","listing":' + $m.id + '}'); "   cancel $($m.id) -> " + (Err $rr); $script:s = SaveOf $rr }
  }
}
"active end: " + (Show)
