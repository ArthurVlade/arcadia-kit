# Narrow down why main's claim returns bad_tab while alts' claims work.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
function PostJ([string]$ck, [string]$path, $body) {
  $f = "$env:TEMP\jl_pt_$([Guid]::NewGuid().ToString('N')).json"
  Set-Content -LiteralPath $f -Value ($body | ConvertTo-Json -Compress) -Encoding ascii -NoNewline
  $raw = & curl.exe -s -w "|%{http_code}" -X POST "$Base$path" -H "Cookie: $ck" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$f" --max-time 60
  Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  if ($i -lt 0) { return @{ code = '000'; raw = $txt } }
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
function ErrOf($r) { if ($r.raw -match '"error":"([a-z_]+)"') { return "$($r.code) $($Matches[1])" }; if ($r.code -eq '200') { return 'ok' }; $m = ($r.raw -replace '\s+',' '); if ($m.Length -gt 80) { $m = $m.Substring(0,80) }; return "$($r.code) $m" }
$accs = Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json
$main = $accs | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $main.email $main.password
if (-not $ck) { "signin failed: $script:SignInError"; exit 1 }
$me = & curl.exe -s "$Base/api/me" -H "Cookie: $ck" -H 'x-arcadia-lang: en' --max-time 30
"me: " + (($me -join ' ') -replace '\s+',' ').Substring(0, [Math]::Min(200, (($me -join ' ')).Length))
# 1) tab echoed back by the /api/me handshake?
$t1 = New-TabToken
"claim t1          -> " + (ErrOf (PostJ $ck '/api/claim' @{ tab = $t1 }))
$t2 = New-TabToken
"claim t2          -> " + (ErrOf (PostJ $ck '/api/claim' @{ tab = $t2 }))
"act t2            -> " + (ErrOf (PostJ $ck '/api/act' @{ tab = $t2; action = @{ type = 'upgrade'; id = 'nonexistent' } }))
"market?tab=t2 GET -> " + (ErrOf (PostJ $ck '/api/market?tab=' + $t2 2>$null))
# claim with number, empty, null
"claim notab       -> " + (ErrOf (PostJ $ck '/api/claim' @{}))
"claim tab num     -> " + (ErrOf (PostJ $ck '/api/claim' @{ tab = 12345 }))
