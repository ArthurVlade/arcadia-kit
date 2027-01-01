# Probe market/cancel + market/list edge codes on the main account.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$acc = (Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json) | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $acc.email $acc.password
if (-not $ck) { "signin failed: $($script:SignInError)"; exit 1 }
$t = New-TabToken
$f = "$env:TEMP\jl_edge.json"

function Call($method, $path, $body = $null, [string]$rawJson = $null) {
  if ($method -eq 'POST') {
    if ($rawJson) { Set-Content -LiteralPath $f -Value $rawJson -Encoding ascii -NoNewline }
    else { Set-Content -LiteralPath $f -Value ($body | ConvertTo-Json -Compress) -Encoding ascii -NoNewline }
    $raw = & curl.exe -s -w "|%{http_code}" -X POST "$Base$path" -H "Cookie: $ck" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$f" --max-time 60
  } else {
    $raw = & curl.exe -s -w "|%{http_code}" "$Base$path" -H "Cookie: $ck" -H "x-arcadia-lang: en" --max-time 60
  }
  $txt = $raw -join ' '
  $i = $txt.LastIndexOf('|')
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
function Tail($s, [int]$n = 200) { if ($s.Length -gt $n) { return '...' + $s.Substring($s.Length - $n) } return $s }

"tab=$t"
$c = Call GET "/api/market?tab=$t"
$j = $c.raw | ConvertFrom-Json
"market http=$($c.code) forSale=$(@($j.forSale).Count) mine=$(@($j.mine).Count)"
$active = @($j.mine | Where-Object { $_.status -eq 'active' })
"active: " + (($active | ForEach-Object { "$($_.id):$($_.currency):$($_.price)" }) -join ' ')

# cancel the cheapest active listing to free a slot and test the live path
$victim = $active | Sort-Object { [int]$_.price } | Select-Object -First 1
if ($victim) {
  $r = Call POST '/api/market/cancel' @{ tab=$t; listing=[int]$victim.id }
  "cancel own active $($victim.id) -> $($r.code) $(Tail $r.raw)"
  "cancel again $($victim.id) -> " + (Call POST '/api/market/cancel' @{ tab=$t; listing=[int]$victim.id }).code + ' ' + $(Tail ((Call POST '/api/market/cancel' @{ tab=$t; listing=[int]$victim.id }).raw))
}

# raw bad listing values on the same live tab
foreach ($lv in @('null', '0', '-1', '"abc"', '1.5', '999999', 'true', '[1]', '{}')) {
  $r = Call POST '/api/market/cancel' $null ('{"tab":"' + $t + '","listing":' + $lv + '}')
  "cancel listing=$lv -> $($r.code) $(Tail $r.raw)"
}

# list a cheap creature for ether, then cancel it
$p = Call POST '/api/claim' @{ tab=$t }
$s = ($p.raw | ConvertFrom-Json).save
$cand = $s.creatures | Where-Object { -not $_.locked -and ($s.squad -notcontains $_.id) -and -not $_.boughtAt } | Sort-Object { [int]$_.rank } | Select-Object -First 1
$cid = [int]$cand.id
$price = [int64](1000 * [Math]::Pow($cand.rank + 1, 2) * $cand.stage)
"picked creature#$cid $($cand.name) r$($cand.rank) s$($cand.stage) lv$($cand.level) price=$price"
$r = Call POST '/api/market/list' @{ tab=$t; id=$cid; currency='ether'; price=$price }
"list -> $($r.code) $(Tail $r.raw 220)"
$c = Call GET "/api/market?tab=$t"
$j = $c.raw | ConvertFrom-Json
$mine = @($j.mine | Where-Object { $_.status -eq 'active' -and [int]$_.creature.id -eq $cid })
"mine matching creature: " + (($mine | ForEach-Object { "$($_.id):$($_.currency):$($_.price)" }) -join ' ')
if ($mine.Count) {
  $lid = [int]$mine[0].id
  $r = Call POST '/api/market/cancel' @{ tab=$t; listing=$lid }
  "cancel own $lid -> $($r.code) $(Tail $r.raw 220)"
}

# list payload edge cases (wrong currency / missing / bad id)
foreach ($case in @('{"tab":"' + $t + '","id":' + $cid + ',"price":100000}',
                    '{"tab":"' + $t + '","id":' + $cid + ',"currency":"usd","price":100000}',
                    '{"tab":"' + $t + '","id":"' + $cid + '","currency":"ether","price":100000}',
                    '{"tab":"' + $t + '","id":' + $cid + ',"currency":"ether","price":1}',
                    '{"tab":"' + $t + '","id":' + $cid + ',"currency":"ether","price":1.5}',
                    '{"tab":"' + $t + '","id":' + $cid + ',"currency":"ether","price":"100000"}')) {
  $r = Call POST '/api/market/list' $null $case
  "list $($case -replace ('"tab":"' + $t + '",?'),'') -> $($r.code) $(Tail $r.raw 200)"
}
