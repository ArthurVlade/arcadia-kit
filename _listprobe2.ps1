# Market list payload edge codes: invalid payloads evaluated before/after creature lookup.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$acc = (Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json) | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $acc.email $acc.password
if (-not $ck) { "signin failed: $($script:SignInError)"; exit 1 }
$t = New-TabToken
$f = "$env:TEMP\jl_list2.json"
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
function Save($r) {
  if ($r.code -ne '200' -and $r.code -ne '422') { return $null }
  if ($r.raw -notmatch '\{') { return $null }
  try { return ($r.raw | ConvertFrom-Json).save } catch { return $null }
}
function FreeId($s, $mk) {
  $listed = @($mk.mine | Where-Object { $_.status -eq 'active' } | ForEach-Object { [int]$_.creature.id })
  $c = $s.creatures | Where-Object { -not $_.locked -and ($s.squad -notcontains [int]$_.id) -and ($listed -notcontains [int]$_.id) -and -not $_.boughtAt } | Sort-Object { [int]$_.rank }, { [int]$_.stage } | Select-Object -First 1
  return $c
}
$null = PostJ '/api/claim' ('{"tab":"' + $t + '"}')
$mk = (GetJ "/api/market?tab=$t").raw | ConvertFrom-Json
$cand = FreeId $s $mk 2>$null
# refresh from a claim echo to get creatures
$cres = PostJ '/api/claim' ('{"tab":"' + $t + '"}')
$s = ($cres.raw | ConvertFrom-Json).save
$cand = FreeId $s $mk
$cid = [int]$cand.id
$min = [int64](1000 * [Math]::Pow($cand.rank + 1, 2) * $cand.stage)
"cand=#$cid $($cand.name) r$($cand.rank) s$($cand.stage) min=$min"
"active: " + ((@($mk.mine | Where-Object { $_.status -eq 'active' }) | ForEach-Object { "$($_.id):$($_.currency):$($_.price):c$($_.creature.id)" }) -join ' ')

function TryList($label, [scriptblock]$mkBody) {
  $b = & $mkBody $cid
  $r = PostJ '/api/market/list' $b
  "{0,-26} -> {1}" -f $label, (Err $r)
  $mk2 = (GetJ "/api/market?tab=$t").raw | ConvertFrom-Json
  $m = @($mk2.mine | Where-Object { $_.status -eq 'active' -and [int]$_.creature.id -eq $cid })
  return @{ r = $r; mine = $m }
}
$wrap = { param($id, $curJson, $priceJson) '{"tab":"' + $t + '","id":' + $id + ',"currency":' + $curJson + ',"price":' + $priceJson + '}' }

# creature 1025 may have been re-created; the id is re-read each time from the live save
$live = $null
$r = $null
$res = & {
  $b = & $wrap $cid '"ether"' ($min - 1); $x = PostJ '/api/market/list' $b
  "min-1     -> " + (Err $x)
  $b = & $wrap $cid '"ether"' $min; $x = PostJ '/api/market/list' $b
  "min       -> " + (Err $x)
  $mk2 = (GetJ "/api/market?tab=$t").raw | ConvertFrom-Json
  $m = @($mk2.mine | Where-Object { $_.status -eq 'active' -and [int]$_.creature.id -eq $cid })
  "  listed: " + (($m | ForEach-Object { "$($_.id):$($_.currency):$($_.price)" }) -join ' ')
  if ($m.Count) {
    $lid = [int]$m[0].id
    $x = PostJ '/api/market/cancel' ('{"tab":"' + $t + '","listing":' + $lid + ',"junk":1}')
    "  cancel $lid (+junk) -> " + (Err $x)
    $s3 = ($x.raw | ConvertFrom-Json).save
    $m2 = @($mk2.mine | Where-Object { $_.status -eq 'active' })
    $c2 = $s3.creatures | Where-Object { $_.uid -eq $cand.uid } | Select-Object -First 1
    if ($c2) { "  re-created same uid as new id #$($c2.id) (old $cid)" ; Set-Content "$env:TEMP\jl_uid.txt" -Value "$($c2.id)" }
  }
}
$res
$newId = if (Test-Path "$env:TEMP\jl_uid.txt") { [int](Get-Content "$env:TEMP\jl_uid.txt" -Raw).Trim() } else { 0 }
"newId=$newId"
if ($newId) {
  $cid = $newId
  foreach ($p in @(@('max+1', '1000000001'), @('min+0.5', "$($min).5"), @('bool price', 'true'), @('null price', 'null'))) {
    $r = PostJ '/api/market/list' (& $wrap $cid '"ether"' $p[1])
    "{0,-26} -> {1}" -f $p[0], (Err $r)
    $mkx = (GetJ "/api/market?tab=$t").raw | ConvertFrom-Json
    $act = @($mkx.mine | Where-Object { $_.status -eq 'active' })
    "   active: " + (($act | ForEach-Object { "$($_.id):$($_.currency):$($_.price):c$($_.creature.id)" }) -join ' ')
    if ($act.Count -gt 5) { "   OVER CAP -> cancel extra 1 by 1"; foreach ($e in $act) { if ($e.status -eq 'active' -and ($act.Count - 5) -gt 0 -and $e.currency -ne 'ether') { $rr = PostJ '/api/market/cancel' ('{"tab":"' + $t + '","listing":' + $e.id + '}'); "   cancel $($e.id) -> " + (Err $rr); break } } else { $rr = PostJ '/api/market/cancel' ('{"tab":"' + $t + '","listing":' + $act[-1].id + '}'); "   cancel $($act[-1].id) -> " + (Err $rr) }; $mkx = (GetJ "/api/market?tab=$t").raw | ConvertFrom-Json; $act = @($mkx.mine | Where-Object { $_.status -eq 'active' }) }
  }
  foreach ($b in @('{"tab":"' + $t + '","id":' + $cid + ',"currency":"usd","price":' + $min + '}',
                    '{"tab":"' + $t + '","id":' + $cid + ',"price":' + $min + '}',
                    '{"tab":"' + $t + '","id":"' + $cid + '","currency":"ether","price":' + $min + '}',
                    '{"tab":"' + $t + '","id":' + $cid + ',"currency":"ether","price":' + $min + ',"extra":1}')) {
    $r = PostJ '/api/market/list' $b
    "{0,-26} -> {1}" -f ($b -replace ('"tab":"' + $t + '",?'), ''), (Err $r)
  }
  $mkz = (GetJ "/api/market?tab=$t").raw | ConvertFrom-Json
  "active end: " + ((@($mkz.mine | Where-Object { $_.status -eq 'active' }) | ForEach-Object { "$($_.id):$($_.currency):$($_.price):c$($_.creature.id)" }) -join ' ')
  $mhz = @($mkz.mine | Where-Object { $_.status -eq 'active' -and [int]$_.creature.id -eq $cid })
  if ($mhz.Count) { "own $($mhz[0].id) expire in: " + [Math]::Round(([long]$mhz[0].expiresAt - [long]$mkz.now)/3600000,2) + 'h' }
}
