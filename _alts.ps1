# Check balances of alt accounts (crystals/ether) to pick the buyer.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$f = "$env:TEMP\jl_alt.json"
function ClaimJ([string]$ck, [string]$t) {
  Set-Content -LiteralPath $f -Value ('{"tab":"' + $t + '"}') -Encoding ascii -NoNewline
  $raw = & curl.exe -s -w "|%{http_code}" -X POST "$Base/api/claim" -H "Cookie: $ck" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$f" --max-time 60
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
$accs = Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json
foreach ($a in $accs) {
  $ck = Sign-In $a.email $a.password
  if (-not $ck) { "{0,-28} signin failed: {1}" -f $a.email, $script:SignInError; Start-Sleep -Seconds 12; continue }
  $t = New-TabToken
  $r = ClaimJ $ck $t
  if ($r.code -ne '200') { "{0,-28} claim {1} {2}" -f $a.email, $r.code, $r.raw; Start-Sleep -Seconds 12; continue }
  $o = $r.raw | ConvertFrom-Json
  $s = $o.save
  if (-not $s) { "{0,-28} claim 200 but no save; keys={1}" -f $a.email, (($o.PSObject.Properties.Name) -join ','); Start-Sleep -Seconds 12; continue }
  "{0,-28} ex={1} crystals={2} coins={3} name={4} cre={5} rev={6}" -f $a.email, $s.ex, $s.crystals, $s.coins, $s.name, $s.creatures.Count, $o.rev
  Start-Sleep -Seconds 10
}
