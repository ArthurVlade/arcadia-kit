# Print the raw market record for listing 31491 (mine) to inspect releaseAt / sold state.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$accs = Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json
$main = $accs | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $main.email $main.password
if (-not $ck) { "signin failed: $script:SignInError"; exit 1 }
$raw = & curl.exe -s "$Base/api/market?tab=all&page=1" -H "Cookie: $ck" -H 'x-arcadia-lang: en' --max-time 60
$m = (($raw -join '') | ConvertFrom-Json)
$row = @($m.mine | Where-Object { [int]$_.id -eq 31491 })
if ($row.Count -eq 0) { "31491 not in mine" } else { $row[0] | ConvertTo-Json -Compress -Depth 6 }
"sold-status in forSale: " + ((@($m.forSale | Where-Object { [int]$_.id -eq 31491 }) | ConvertTo-Json -Compress -Depth 5))
"now: $($m.at)"
