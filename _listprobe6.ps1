# Single-tab probe: cap error code with a second free creature, then price/payload shape edges.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$acc = (Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json) | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $acc.email $acc.password
if (-not $ck) { "signin failed: $($script:SignInError)"; exit 1 }
$t = New-TabToken
$script:tab = $t
$f = "$env:TEMP\jl_list6.json"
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
function Refresh { $script:s = SaveOf (PostJ '/api/claim' ('{"tab":"' + $tab + '"}')) }
function FreeCands {
  $m = Mk
  $listed = @(Act $m | ForEach-Object { [int]$_.creature.id })
  return @($script:s.creatures | Where-Object { -not $_.locked -and ($script:s.squad -notcontains [int]$_.id) -and ($listed -notcontains [int]$_.id) -and -not $_.boughtAt } | Sort-Object { [int]$_.rank }, { [int]$_.stage })
}
function MinOf($c) { return [int64](1000 * [Math]::Pow([int]$c.rank + 1, 2) * [int]$c.stage) }
function CancelId([int]$lid) { $rr = PostJ '/api/market/cancel' ('{"tab":"' + $tab + '","listing":' + $lid + '}'); $script:s = SaveOf $rr; return $rr }

$r = PostJ '/api/claim' ('{"tab":"' + $t + '"}'); $script:s = SaveOf $r
"claim=$($r.code) active: " + (Show)

# --- cap error: fill to 5 with distinct creatures, then list a 6th ---
for ($i = 0; $i -lt 6; $i++) {
  $m = Mk
  $n = (Act $m).Count
  if ($n -ge 5) { break }
  $cs = FreeCands
  if (-not $cs.Count) { Refresh; $cs = FreeCands }
  $c = $cs[0]
  $r = PostJ '/api/market/list' ('{"tab":"' + $t + '","id":' + [int]$c.id + ',"currency":"ether","price":' + (MinOf $c) + '}')
  "list #$($c.id) -> " + (Err $r)
}
"active now: " + (Show)
$cs = FreeCands
if ($cs.Count) {
  $c = $cs[0]
  $r = PostJ '/api/market/list' ('{"tab":"' + $t + '","id":' + [int]$c.id + ',"currency":"ether","price":' + (MinOf $c) + '}')
  "6th creature #$($c.id) -> " + (Err $r)
}
"active: " + (Show)

# --- price edges: free a slot, list with each price, cancel, repeat ---
$edges = @(
  @{ n = 'min+0.5'; pp = { param($min) "$min.5" } },
  @{ n = 'max 1e9'; pp = { param($min) '1000000000' } },
  @{ n = 'max+1'; pp = { param($min) '1000000001' } },
  @{ n = 'string'; pp = { param($min) '"' + $min + '"' } },
  @{ n = 'bool'; pp = { param($min) 'true' } },
  @{ n = 'null'; pp = { param($min) 'null' } },
  @{ n = 'neg'; pp = { param($min) '-5' } },
  @{ n = 'zero'; pp = { param($min) '0' } },
  @{ n = 'exp+1'; pp = { param($min) '1e12' } }
)
foreach ($e in $edges) {
  $m = Mk
  if ((Act $m).Count -ge 5) { $t0 = Act $m | Sort-Object { [int64]$_.price } | Select-Object -First 1; $x = CancelId ([int]$t0.id); "  (freed $($t0.id) -> " + (Err $x) + ")" ; $script:s = SaveOf $x }
  $cs = FreeCands
  if (-not $cs.Count) { Refresh; $cs = FreeCands }
  if (-not $cs.Count) { "NO CANDIDATE"; break }
  $c = $cs[0]; $min = MinOf $c
  $pj = & $e.pp $min
  $r = PostJ '/api/market/list' ('{"tab":"' + $t + '","id":' + [int]$c.id + ',"currency":"ether","price":' + $pj + '}')
  "{0,-9} -> {1}" -f $e.n, (Err $r)
  $m = Mk
  $mine = Act $m | Where-Object { [int]$_.creature.id -eq [int]$c.id } | Select-Object -First 1
  if ($mine) { $x = CancelId ([int]$mine.id); "   cancel $($mine.id) -> " + (Err $x) }
}

# --- payload shape edges ---
$shapes = @(
  @{ n = 'usd cur'; b = { param($c, $min) '{"tab":"' + $t + '","id":' + [int]$c.id + ',"currency":"usd","price":' + $min + '}' } },
  @{ n = 'no cur'; b = { param($c, $min) '{"tab":"' + $t + '","id":' + [int]$c.id + ',"price":' + $min + '}' } },
  @{ n = 'cur null'; b = { param($c, $min) '{"tab":"' + $t + '","id":' + [int]$c.id + ',"currency":null,"price":' + $min + '}' } },
  @{ n = 'id string'; b = { param($c, $min) '{"tab":"' + $t + '","id":"' + [int]$c.id + '","currency":"ether","price":' + $min + '}' } },
  @{ n = 'extra key'; b = { param($c, $min) '{"tab":"' + $t + '","id":' + [int]$c.id + ',"currency":"ether","price":' + $min + ',"extra":1}' } },
  @{ n = 'crystals min'; b = { param($c, $min) '{"tab":"' + $t + '","id":' + [int]$c.id + ',"currency":"crystals","price":' + $min + '}' } }
)
foreach ($e in $shapes) {
  $m = Mk
  if ((Act $m).Count -ge 5) { $t0 = Act $m | Sort-Object { [int64]$_.price } | Select-Object -First 1; $x = CancelId ([int]$t0.id); $script:s = SaveOf $x }
  $cs = FreeCands
  if (-not $cs.Count) { Refresh; $cs = FreeCands }
  if (-not $cs.Count) { "NO CANDIDATE"; break }
  $c = $cs[0]; $min = MinOf $c
  $body = & $e.b $c $min
  $r = PostJ '/api/market/list' $body
  "{0,-14} -> {1}" -f $e.n, (Err $r)
  $m = Mk
  $mine = Act $m | Where-Object { [int]$_.creature.id -eq [int]$c.id } | Select-Object -First 1
  if ($mine) { $x = CancelId ([int]$mine.id); "   cancel $($mine.id) -> " + (Err $x) }
}
"active end: " + (Show)
