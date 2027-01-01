# Verify seller side after the sale: Sign-In, claim with a fresh tab, report balance + listings.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
function Call([string]$ck, [string]$path, [string]$json) {
  $f = "$env:TEMP\jl_v_$([Guid]::NewGuid().ToString('N')).json"
  Set-Content -LiteralPath $f -Value $json -Encoding ascii -NoNewline
  $a = @('-s', '-w', '|%{http_code}', '-X', 'POST', "$Base$path", '-H', "Cookie: $ck", '-H', 'x-arcadia-lang: en', '-H', 'Content-Type: application/json', '--data-binary', "@$f", '--max-time', '60')
  $raw = & curl.exe @a
  Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  if ($i -lt 0) { return @{ code = '000'; raw = $txt } }
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
function ErrOf($r) { if ($r.raw -match '"error":"([a-z_]+)"') { return "$($r.code) $($Matches[1])" }; if ($r.code -eq '200') { return '200 ok' }; $m = ($r.raw -replace '\s+',' '); if ($m.Length -gt 100) { $m = $m.Substring(0,100) }; return "$($r.code) $m" }
$accs = Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json
$main = $accs | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ckM = $null
for ($k = 0; $k -lt 3 -and -not $ckM; $k++) { $ckM = Sign-In $main.email $main.password; if (-not $ckM) { Start-Sleep -Seconds 25 } }
if (-not $ckM) { "signin failed: $script:SignInError"; exit 1 }
$o = $null
for ($i = 0; $i -lt 6 -and -not $o; $i++) {
  $r = Call $ckM '/api/claim' ('{"tab":"' + (New-TabToken) + '"}')
  if ($r.code -eq '200') { $o = $r.raw | ConvertFrom-Json; break }
  "claim try $i -> " + (ErrOf $r)
  Start-Sleep -Seconds 8
}
if (-not $o) { exit 1 }
$s = $o.save
"main: ex=$($s.ex) crystals=$($s.crystals) coins=$($s.coins) cre=$($s.creatures.Count) rev=$($o.rev)"
"result: " + ($o.result | ConvertTo-Json -Compress -Depth 4)
$mk = $o.market
if ($mk) {
  "mine(active): " + ((@($mk.mine) | Where-Object { $_.status -eq 'active' } | ForEach-Object { "$($_.id):$($_.currency):$($_.price):c$($_.creature.id)" }) -join ' ')
  "mine(other):  " + ((@($mk.mine) | Where-Object { $_.status -ne 'active' } | ForEach-Object { "$($_.id):$($_.status):$($_.price):c$($_.creature.id):rel=$($_.releaseAt)" }) -join ' ')
} else { "no market in claim echo" }
"still has #1041: " + (@($s.creatures | Where-Object { [int]$_.id -eq 1041 }).Count)
