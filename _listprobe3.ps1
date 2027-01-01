# Market list/cancel: one session, one tab, cap respected.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$acc = (Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json) | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $acc.email $acc.password
if (-not $ck) { "signin failed: $($script:SignInError)"; exit 1 }
$t = New-TabToken
$f = "$env:TEMP\jl_list3.json"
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
function Mk() { return ((GetJ "/api/market?tab=$t").raw | ConvertFrom-Json) }
function Act($mk) { return @($mk.mine | Where-Object { $_.status -eq 'active' }) }
function Show($mk) { return ((Act $mk | ForEach-Object { "$($_.id):$($_.currency):$($_.price):c$($_.creature.id)" }) -join ' ') }

$res = PostJ '/api/claim' ('{"tab":"' + $t + '"}')
$s = ($res.raw | ConvertFrom-Json).save
$mk = Mk
"rev=$((($res.raw | ConvertFrom-Json).rev)) cre=$($s.creatures.Count) active(" + (Act $mk).Count + "): " + (Show $mk)

# free a slot by cancelling the 1e9 test listing if it's still there
$big = Act $mk | Where-Object { $_.price -eq '1000000000' -or [int64]$_.price -eq 1000000000 } | Select-Object -First 1
if ($big) { $r = PostJ '/api/market/cancel' ('{"tab":"' + $t + '","listing":' + $big.id + '}'); "cancel 1e9 listing $($big.id) -> " + (Err $r); $mk = Mk; "active(" + (Act $mk).Count + "): " + (Show $mk) }

function FreeCand($s, $mk) {
  $listed = @(Act $mk | ForEach-Object { [int]$_.creature.id })
  return $s.creatures | Where-Object { -not $_.locked -and ($s.squad -notcontains [int]$_.id) -and ($listed -notcontains [int]$_.id) -and -not $_.boughtAt } | Sort-Object { [int]$_.rank }, { [int]$_.stage } | Select-Object -First 1
}
function ListOne([int]$id, [string]$curJson, [string]$priceJson, [string]$label) {
  $b = '{"tab":"' + $t + '","id":' + $id + ',"currency":' + $curJson + ',"price":' + $priceJson + '}'
  $r = PostJ '/api/market/list' $b
  "{0,-24} -> {1}" -f $label, (Err $r)
  return $r
}
function Refresh() { $script:s = (PostJ '/api/claim' ('{"tab":"' + $t + '"}')).raw | ConvertFrom-Json | ForEach-Object { $_.save } }

$cand = FreeCand $s $mk
$cid = [int]$cand.id; $min = [int64](1000 * [Math]::Pow($cand.rank + 1, 2) * $cand.stage)
"cand=#$cid $($cand.name) r$($cand.rank) s$($cand.stage) min=$min"

# price edges, cancelling after each success so the cap stays free
foreach ($p in @(@('min-1', ($min - 1)), @('min+0.5', "$min.5"), @('max 1e9', '1000000000'), @('max+1', '1000000001'), @('string price', '"' + $min + '"'), @('bool price', 'true'), @('null price', 'null'), @('neg', '-5'), @('0', '0'))) {
  $mk = Mk
  $cand = FreeCand $s $mk
  if (-not $cand) { Refresh; $mk = Mk; $cand = FreeCand $s $mk }
  $cid = [int]$cand.id
  $r = ListOne $cid '"ether"' $p[1] $p[0]
  if ($r.code -eq '200') {
    $mk = Mk
    $m = Act $mk | Where-Object { [int]$_.creature.id -eq $cid } | Select-Object -First 1
    if ($m) {
      if ($p[0] -eq 'max 1e9') { "   expiresIn=" + [Math]::Round(([long]$m.expiresAt - [long]$mk.now) / 3600000, 2) + 'h' ; $script:bigId = $m.id }
      $rr = PostJ '/api/market/cancel' ('{"tab":"' + $t + '","listing":' + $m.id + '}')
      "   cancel $($m.id) -> " + (Err $rr)
      Refresh; $mk = Mk
      # find the re-created creature via uid: take it from claim save by matching name+species is unsafe; re-pick a free one each time
    }
  }
  $mk = Mk
  if ((Act $mk).Count -ge 5) { "   CAP full: " + (Show $mk) }
}

# payload shape edges
$mk = Mk; Refresh; $mk = Mk
$cand = FreeCand $script:s $mk
$cid = [int]$cand.id
foreach ($b in @('{"tab":"' + $t + '","id":' + $cid + ',"currency":"usd","price":' + $min + '}',
                  '{"tab":"' + $t + '","id":' + $cid + ',"price":' + $min + '}',
                  '{"tab":"' + $t + '","id":"' + $cid + '","currency":"ether","price":' + $min + '}',
                  '{"tab":"' + $t + '","id":' + $cid + ',"currency":"ether","price":' + $min + ',"extra":1}',
                  '{"tab":"' + $t + '","id":' + $cid + ',"currency":null,"price":' + $min + '}',
                  '{"tab":"' + $t + '","id":' + $cid + ',"currency":"crystals","price":' + $min + '}')) {
  $r = PostJ '/api/market/list' $b
  "{0,-52} -> {1}" -f ($b -replace ('"tab":"' + $t + '",?'), ''), (Err $r)
  $mk = Mk
  $m = Act $mk | Where-Object { [int]$_.creature.id -eq $cid } | Select-Object -First 1
  if ($m) { $rr = PostJ '/api/market/cancel' ('{"tab":"' + $t + '","listing":' + $m.id + '}'); "   cancel $($m.id) -> " + (Err $rr); Refresh; $mk = Mk; $cand = FreeCand $script:s $mk; if ($cand) { $cid = [int]$cand.id } }
}
$mk = Mk
"active end(" + (Act $mk).Count + "): " + (Show $mk)
