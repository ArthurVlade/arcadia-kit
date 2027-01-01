# Main lists an ether pet; alt buys after confirming seller CrimsonPeriods.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$f = "$env:TEMP\jl_sale.json"
function Call([string]$ck, [string]$method, [string]$path, [string]$json) {
  $args2 = @('-s', '-w', '|%{http_code}', '-X', $method, "$Base$path", '-H', "Cookie: $ck", '-H', 'x-arcadia-lang: en')
  if ($json) {
    Set-Content -LiteralPath $f -Value $json -Encoding ascii -NoNewline
    $args2 += @('-H', 'Content-Type: application/json', '--data-binary', "@$f")
  }
  $raw = & curl.exe @args2 --max-time 60
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
function ErrOf($r) { if ($r.raw -match '"error":"([a-z_]+)"') { return "$($r.code) $($Matches[1])" } elseif ($r.code -eq '200') { return '200 ok' } else { return $r.code + ' ' + $r.raw.Substring(0, [Math]::Min(140, $r.raw.Length)) } }

$accs = Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json
$main = $accs | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$alt = $accs | Where-Object { $_.email -like 'Vlaxis1*' } | Select-Object -First 1

# ---- MAIN: sign in, one tab, list an ether pet ----
$ckM = Sign-In $main.email $main.password
if (-not $ckM) { "main signin failed: $script:SignInError"; exit 1 }
$tM = New-TabToken
$r = Call $ckM 'POST' '/api/claim' ('{"tab":"' + $tM + '"}')
if ($r.code -ne '200') { "main claim " + (ErrOf $r); exit 1 }
$o = $r.raw | ConvertFrom-Json; $s = $o.save
$mk = (Call $ckM 'GET' "/api/market?tab=$tM" '').raw | ConvertFrom-Json
$active = @($mk.mine | Where-Object { $_.status -eq 'active' })
"main active(" + $active.Count + "): " + (($active | ForEach-Object { "$($_.id):$($_.currency):$($_.price):c$($_.creature.id)" }) -join ' ')
$listed = @($active | ForEach-Object { [int]$_.creature.id })
$c = $s.creatures | Where-Object { -not $_.locked -and ($s.squad -notcontains [int]$_.id) -and ($listed -notcontains [int]$_.id) -and -not $_.boughtAt -and ($s.training -notcontains [int]$_.id) } | Sort-Object { -[int]$_.rank }, { -[int]$_.stage } | Select-Object -First 1
if (-not $c) { "no free creature on main"; exit 1 }
$cid = [int]$c.id; $min = [int64](1000 * [Math]::Pow([int]$c.rank + 1, 2) * [int]$c.stage)
"listing creature #$cid $($c.name) r$($c.rank) s$($c.stage) min=$min"
if ($active.Count -ge 5) {
  $drop = $active | Where-Object { "$($_.id)" -notin @('28267', '28271', '28275') } | Select-Object -First 1
  if (-not $drop) { $drop = $active | Sort-Object { [int64]$_.price } | Select-Object -First 1 }
  $rr = Call $ckM 'POST' '/api/market/cancel' ('{"tab":"' + $tM + '","listing":' + $drop.id + '}')
  "freed $($drop.id) -> " + (ErrOf $rr)
}
$price = $min
$r = Call $ckM 'POST' '/api/market/list' ('{"tab":"' + $tM + '","id":' + $cid + ',"currency":"ether","price":' + $price + '}')
"main list #$cid @ $price -> " + (ErrOf $r)
if ($r.code -ne '200') { exit 1 }
$mk = (Call $ckM 'GET' "/api/market?tab=$tM" '').raw | ConvertFrom-Json
$mineRow = @($mk.mine | Where-Object { $_.status -eq 'active' -and [int]$_.creature.id -eq $cid }) | Select-Object -First 1
if (-not $mineRow) { "listing row not found"; exit 1 }
$lid = [int]$mineRow.id
"LISTED id=$lid seller=$($mineRow.seller) cur=$($mineRow.currency) price=$($mineRow.price) name=$($mineRow.creature.name) exp=$($mineRow.expiresAt)"

# ---- ALT: sign in, one tab, confirm seller, buy ----
Start-Sleep -Seconds 5
$ckA = Sign-In $alt.email $alt.password
if (-not $ckA) { "alt signin failed: $($script:SignInError)"; exit 1 }
$tA = New-TabToken
$r = Call $ckA 'POST' '/api/claim' ('{"tab":"' + $tA + '"}')
if ($r.code -ne '200') { "alt claim " + (ErrOf $r); exit 1 }
$oA = $r.raw | ConvertFrom-Json
"alt before: ex=$($oA.save.ex) crystals=$($oA.save.crystals) cre=$($oA.save.creatures.Count) name=$($oA.save.name)"

$all = (Call $ckA 'GET' '/api/market?tab=all&page=1' '').raw | ConvertFrom-Json
$row = @($all.forSale) + @($all.listings) + @($all.market) | Where-Object { $_ -and [int]$_.id -eq $lid } | Select-Object -First 1
if (-not $row) {
  # search paged all
  for ($p = 2; $p -le 6 -and -not $row; $p++) {
    $pg = (Call $ckA 'GET' "/api/market?tab=all&page=$p" '').raw | ConvertFrom-Json
    $row = @($pg.forSale) + @($pg.listings) + @($pg.market) | Where-Object { $_ -and [int]$_.id -eq $lid } | Select-Object -First 1
  }
}
if ($row) { "alt sees listing: id=$($row.id) seller=$($row.seller) cur=$($row.currency) price=$($row.price) name=$($row.creature.name) mine=$($row.mine)" } else { "alt does not see listing $lid in forSale paging" }
if (-not $row -or $row.seller -ne 'CrimsonPeriods') { "SELLER CHECK FAILED - aborting buy"; exit 1 }
"SELLER CONFIRMED: $($row.seller) - buying"
$r = Call $ckA 'POST' '/api/market/buy' ('{"tab":"' + $tA + '","listing":' + $lid + '}')
"alt buy -> " + (ErrOf $r)
if ($r.code -eq '200') {
  $b = $r.raw | ConvertFrom-Json
  "alt after: ex=$($b.save.ex) crystals=$($b.save.crystals) cre=$($b.save.creatures.Count)"
  $got = $b.save.creatures | Where-Object { [int]$_.id -eq $cid -or $_.name -eq $c.name } | Select-Object -First 1
  "alt got: " + ($b.save.creatures | Sort-Object { [int]$_.id } | Select-Object -Last 2 | ForEach-Object { "#$($_.id) $($_.name) boughtAt=$($_.boughtAt) heldUntil=$($_.heldUntil)" }) -join ' | '
}
