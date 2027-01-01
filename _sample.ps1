# Print a few creatures + squad fields from an alt save, to confirm grade/squad field names.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$acc = (Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json) | Where-Object { $_.email -like 'Vlaxis1*' } | Select-Object -First 1
$ck = Sign-In $acc.email $acc.password
$t = New-TabToken
$f = "$env:TEMP\jl_samp.json"
Set-Content -LiteralPath $f -Value ('{"tab":"' + $t + '"}') -Encoding ascii -NoNewline
$raw = & curl.exe -s -X POST "$Base/api/claim" -H "Cookie: $ck" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$f" --max-time 60
$o = ($raw -join '') | ConvertFrom-Json
$s = $o.save
"save keys: " + ($s.PSObject.Properties.Name -join ', ')
"--- sample creatures ---"
foreach ($c in @($s.creatures)[0..2]) { $c | ConvertTo-Json -Compress -Depth 3 }
"--- squad/training-ish fields ---"
foreach ($p in $s.PSObject.Properties) {
  if ($p.Name -match 'squad|train|team|party') { "$($p.Name) = " + ($p.Value | ConvertTo-Json -Compress -Depth 3) }
}
