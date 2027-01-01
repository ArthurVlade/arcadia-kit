# Inspect alt save for bag capacity fields.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$f = "$env:TEMP\jl_bag.json"
$accs = Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json
$alt = $accs | Where-Object { $_.email -like 'Vlaxis1*' } | Select-Object -First 1
$ck = Sign-In $alt.email $alt.password
if (-not $ck) { "signin failed: $script:SignInError"; exit 1 }
$t = New-TabToken
Set-Content -LiteralPath $f -Value ('{"tab":"' + $t + '"}') -Encoding ascii -NoNewline
$raw = & curl.exe -s -X POST "$Base/api/claim" -H "Cookie: $ck" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$f" --max-time 60
$o = $raw -join '' | ConvertFrom-Json
$s = $o.save
"top keys: " + ($o.PSObject.Properties.Name -join ', ')
"save keys: " + ($s.PSObject.Properties.Name -join ', ')
"creatures: " + @($s.creatures).Count
foreach ($p in $s.PSObject.Properties) {
  if ($p.Name -match 'bag|slot|cap|inv|limit|size|count') { "  $($p.Name) = $($p.Value)" }
}
