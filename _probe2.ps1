. .\botlib.ps1
$a = (Get-Content -Raw .\accounts.json | ConvertFrom-Json) | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $a.email $a.password
"signin=$($ck -ne $null) err=$script:SignInError"
$t = New-TabToken
Set-Content -LiteralPath .\tabs\ProbeHar.txt -Value $t -Encoding ascii -NoNewline
Set-Content -LiteralPath .\cookies\ProbeHar.txt -Value $ck -Encoding ascii -NoNewline
$of = "$env:TEMP\probe_claim.json"
$bf = "$env:TEMP\probe_claim_body.json"
Set-Content -LiteralPath $bf -Value (@{ tab=$t } | ConvertTo-Json -Compress) -Encoding ascii -NoNewline
$code = & curl.exe -s -o $of -w "%{http_code}" -X POST "https://arcadia.idles.online/api/claim" -H "Cookie: $ck" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$bf" --max-time 60
"claim http=$code"
if ($code -ne '200') { "body=" + (Get-Content -LiteralPath $of -Raw); return }
$env = Get-Content -LiteralPath $of -Raw | ConvertFrom-Json
$s = $env.save
$now = [long]$env.now
"now=$now"
$mj = $env.market | ConvertTo-Json -Depth 4 -Compress
"market env: " + $mj.Substring(0, [Math]::Min(1500, $mj.Length))
"squad=" + ($s.squad -join ',') + " training=" + ($s.training -join ',') + " coins=$($s.coins) crystals=$($s.crystals) ex=$($s.ex)"
"-- creatures:"
foreach ($c in $s.creatures) {
  $lock = ''
  if ($c.locked) { $lock = 'LOCK' }
  $rs = ''
  if ($c.boughtAt) { $rs = 'bought+' + [Math]::Round(($now - [long]$c.boughtAt)/3600000, 1) + 'h' }
  if ($c.heldUntil) { $rs += ' held+' + [Math]::Round(([long]$c.heldUntil - $now)/3600000, 1) + 'h' }
  "{0,4} r{1} st{2} fin{3} lv{4,3} aw{5,3} {6,-8} {7,-12} {8} {9}" -f $c.id, $c.rank, $c.stage, $c.final, $c.level, [int]$c.awaken, $c.species, $c.name, $lock, $rs
}
"--- market listings mine:"
$mk = & curl.exe -s --max-time 60 -H "Cookie: $ck" -H "x-arcadia-lang: en" "https://arcadia.idles.online/api/market?tab=$t"
$mkj = $mk | ConvertFrom-Json
"market keys: " + (($mkj.PSObject.Properties | ForEach-Object { $_.Name }) -join ', ')
if ($mkj.mine) { "mine value: " + ($mkj.mine | ConvertTo-Json -Depth 4 -Compress) }; $mine = @($mkj.forSale | Where-Object { $_.mine -or ($_.creature.by -eq $s.uid) })
"forSale mine: $($mine.Count) / total " + @($mkj.forSale).Count
$mine | ForEach-Object { "  id=$($_.id) cur=$($_.currency) price=$($_.price) cid=$($_.creature.id) r$($_.creature.rank) st$($_.creature.stage) fin$($_.creature.final) lv$($_.creature.level)" }

