# Isolate the bad_tab condition: one token, claim -> act, vs claim alone.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
function PostJ([string]$ck, [string]$path, $body) {
  $f = "$env:TEMP\jl_p4_$([Guid]::NewGuid().ToString('N')).json"
  if ($body) { Set-Content -LiteralPath $f -Value ($body | ConvertTo-Json -Compress) -Encoding ascii -NoNewline; $d = "@$f" } else { $d = '{}' }
  $raw = & curl.exe -s -w "|%{http_code}" -X POST "$Base$path" -H "Cookie: $ck" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary $d --max-time 60
  Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  if ($i -lt 0) { return @{ code = '000'; raw = $txt } }
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
function ErrOf($r) { if ($r.raw -match '"error":"([a-z_]+)"') { return "$($r.code) $($Matches[1])" }; if ($r.code -eq '200') { return 'ok' }; $m = ($r.raw -replace '\s+',' '); if ($m.Length -gt 90) { $m = $m.Substring(0,90) }; return "$($r.code) $m" }
$accs = Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json
$main = $accs | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1

# A) sticky session: claim token reused for claim + act
$ck = Sign-In $main.email $main.password
if (-not $ck) { "signin failed: $script:SignInError"; exit 1 }
$t = New-TabToken
"#A claim t   -> " + (ErrOf (PostJ $ck '/api/claim' @{ tab = $t }))
"#A act same  -> " + (ErrOf (PostJ $ck '/api/act' @{ tab = $t; action = @{ type = 'upgrade'; id = 'nope' } }))
"#A claim t   -> " + (ErrOf (PostJ $ck '/api/claim' @{ tab = $t }))
"#A claim t2  -> " + (ErrOf (PostJ $ck '/api/claim' @{ tab = (New-TabToken) }))
"#A claim t   -> " + (ErrOf (PostJ $ck '/api/claim' @{ tab = $t }))

# B) raw sign-in + immediate claim, 3 rounds, no /api/me in between
for ($i = 0; $i -lt 3; $i++) {
  $raw = & curl.exe -s -i -c "$env:TEMP\jl_ck.txt" -X POST "$Base/api/auth/signin" -H 'Content-Type: application/json' -H 'x-arcadia-lang: en' --data-binary ('{"email":"' + $main.email + '","password":"' + $main.password + '"}') --max-time 60
  $lines = ($raw -join "`n") -split "`r?`n"
  $sc = ($lines | Where-Object { $_ -match '^set-cookie:' }) -replace '^set-cookie:\s*', ''
  $ckB = ($sc | ForEach-Object { ($_ -split ';')[0] }) -join '; '
  "$($lines[0]) cklen=$($ckB.Length) -> claim " + (ErrOf (PostJ $ckB '/api/claim' @{ tab = (New-TabToken) }))
  Start-Sleep -Seconds 3
}
