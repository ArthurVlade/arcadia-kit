# Re-check main's Ether/coins across two separate claims (10s apart).
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
function Call([string]$ck, [string]$path, [string]$json) {
  $f = "$env:TEMP\jl_x_$([Guid]::NewGuid().ToString('N')).json"
  Set-Content -LiteralPath $f -Value $json -Encoding ascii -NoNewline
  $raw = & curl.exe -s -w "|%{http_code}" -X POST "$Base$path" -H "Cookie: $ck" -H 'x-arcadia-lang: en' -H 'Content-Type: application/json' --data-binary "@$f" --max-time 60
  Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  if ($i -lt 0) { return @{ code = '000'; raw = $txt } }
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
$accs = Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json
$main = $accs | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $main.email $main.password
if (-not $ck) { "signin failed: $script:SignInError"; exit 1 }
foreach ($n in 1..2) {
  $r = Call $ck '/api/claim' ('{"tab":"' + (New-TabToken) + '"}')
  if ($r.code -ne '200') { "try${n} -> $($r.code) $($r.raw.Substring(0,[Math]::Min(120,$r.raw.Length)))"; Start-Sleep -Seconds 10; continue }
  $o = $r.raw | ConvertFrom-Json
  $s = $o.save
  "try${n}: ex=$($s.ex) coins=$($s.coins) crystals=$($s.crystals) rev=$($o.rev) now=$($o.now)"
  "try${n}: result=" + ($o.result | ConvertTo-Json -Compress -Depth 4)
  Start-Sleep -Seconds 10
}

