# Market list and cancel edge codes + price bounds, all on one live tab.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$acc = (Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json) | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $acc.email $acc.password
if (-not $ck) { "signin failed: $($script:SignInError)"; exit 1 }
$t = New-TabToken
$f = "$env:TEMP\jl_list.json"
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
$p = PostJ '/api/claim' ('{"tab":"' + $t + '"}')
$env0 = $p.raw | ConvertFrom-Json
$s = $env0.save
"claim=$($p.code) rev=$($env0.rev) coins=$($s.coins) ex=$($s.ex) crystals=$($s.crystals) cre=$($s.creatures.Count)"
$mk = (GetJ "/api/market?tab=$t").raw | ConvertFrom-Json
$active = @($mk.mine | Where-Object { $_.status -eq 'active' })
"active now: " + (($active | ForEach-Object { "$($_.id):$($_.currency):$($_.price):$($_.creature.id)" }) -join ' ')

# pick a rank-4 stage-1 creature not listed, not in squad: min = 1000*(r+1)^2*stage
$listed = @($active | ForEach-Object { [int]$_.creature.id })
$cand = $s.creatures | Where-Object { -not $_.locked -and ($s.squad -notcontains $_.id) -and ($listed -notcontains [int]$_.id) } | Sort-Object { [int]$_.rank }, { [int]$_.stage } | Select-Object -First 1
$cid = [int]$cand.id
$min = [int64](1000 * [Math]::Pow($cand.rank + 1, 2) * $cand.stage)
"cand=#$cid $($cand.name) r$($cand.rank) s$($cand.stage) min=$min"

$body = { param($id, $cur, $priceExpr) '{"tab":"' + $t + '","id":' + $id + ',"currency":' + $cur + ',"price":' + $priceExpr + '}' }
"list min-1   -> " + (Err (PostJ '/api/market/list' (& $body $cid '"ether"' ($min - 1))))
"list min     -> " + (Err (PostJ '/api/market/list' (& $body $cid '"ether"' $min)))
$mk = (GetJ "/api/market?tab=$t").raw | ConvertFrom-Json
$mine = @($mk.mine | Where-Object { $_.status -eq 'active' -and [int]$_.creature.id -eq $cid })
"  created: " + (($mine | ForEach-Object { "$($_.id):$($_.currency):$($_.price):exp=$($_.expiresAt)" }) -join ' ') + " forSale=$(@($mk.forSale).Count)"
$lid = if ($mine.Count) { [int]$mine[0].id } else { 0 }
if ($lid) {
  "list again same creature -> " + (Err (PostJ '/api/market/list' (& $body $cid '"ether"' $min)))
  "cancel $lid -> " + (Err (PostJ '/api/market/cancel' ('{"tab":"' + $t + '","listing":' + $lid + '}')))
}
"list max 1e9 -> " + (Err (PostJ '/api/market/list' (& $body $cid '"ether"' 1000000000)))
$mk = (GetJ "/api/market?tab=$t").raw | ConvertFrom-Json
$mine = @($mk.mine | Where-Object { $_.status -eq 'active' -and [int]$_.creature.id -eq $cid })
$lid = if ($mine.Count) { [int]$mine[0].id } else { 0 }
"  created: " + (($mine | ForEach-Object { "$($_.id):$($_.currency):$($_.price)" }) -join ' ')
if ($lid) { "cancel $lid -> " + (Err (PostJ '/api/market/cancel' ('{"tab":"' + $t + '","listing":' + $lid + '}'))) }
"list max+1   -> " + (Err (PostJ '/api/market/list' (& $body $cid '"ether"' 1000000001)))
"list min+0.5 -> " + (Err (PostJ '/api/market/list' (& $body $cid '"ether"' ($min + 0.5))))
"list string  -> " + (Err (PostJ '/api/market/list' (& $body $cid '"ether"' ('"' + $min + '"'))))
"list no cur  -> " + (Err (PostJ '/api/market/list' ('{"tab":"' + $t + '","id":' + $cid + ',"price":' + $min + '}')))
"list bad cur -> " + (Err (PostJ '/api/market/list' (& $body $cid '"usd"' $min)))
"list crystals huge -> " + (Err (PostJ '/api/market/list' (& $body $cid '"crystals"' 2000)))
"list bad id  -> " + (Err (PostJ '/api/market/list' (& $body 999999 '"ether"' $min)))
"list idle cur -> " + (Err (PostJ '/api/market/list' ('{"tab":"' + $t + '","id":' + $cid + ',"currency":"ether","price":' + $min + ',"extra":1}')))
$mk = (GetJ "/api/market?tab=$t").raw | ConvertFrom-Json
"active end: " + ((@($mk.mine | Where-Object { $_.status -eq 'active' }) | ForEach-Object { "$($_.id):$($_.currency):$($_.price)" }) -join ' ')
