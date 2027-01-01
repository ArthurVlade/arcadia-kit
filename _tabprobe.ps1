# Determine what "tab" actually is on the market endpoints, and what triggers other_tab / bad_tab.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$acc = (Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json) | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ck = Sign-In $acc.email $acc.password
if (-not $ck) { "signin failed: $($script:SignInError)"; exit 1 }
$f = "$env:TEMP\jl_tab.json"
function PostJ($path, $body) {
  Set-Content -LiteralPath $f -Value ($body | ConvertTo-Json -Compress) -Encoding ascii -NoNewline
  $raw = & curl.exe -s -w "|%{http_code}" -X POST "$Base$path" -H "Cookie: $ck" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$f" --max-time 60
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
function GetJ($path) {
  $raw = & curl.exe -s -w "|%{http_code}" "$Base$path" -H "Cookie: $ck" -H "x-arcadia-lang: en" --max-time 60
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
function Short($s) { if ($s.Length -gt 160) { return '...' + $s.Substring($s.Length - 160) } return $s }

$t1 = New-TabToken
"t1=$t1"
# what does a market GET set / require?
$raw = & curl.exe -s -D "$env:TEMP\jl_hdr.txt" -o "$env:TEMP\jl_mk.json" -w "%{http_code}" "$Base/api/market?tab=$t1" -H "Cookie: $ck" -H "x-arcadia-lang: en" --max-time 60
"GET market?tab=t1 -> $raw  set-cookie: " + ((Select-String -Path "$env:TEMP\jl_hdr.txt" -Pattern 'set-cookie' -SimpleMatch | ForEach-Object { $_.Line }) -join ' || ')
"claim t1 -> " + (PostJ '/api/claim' @{ tab=$t1 }).code
$t2 = New-TabToken
"claim t2 -> " + (PostJ '/api/claim' @{ tab=$t2 }).code
# cancel on the OLDER tab after a second tab was used
$r = PostJ '/api/market/cancel' @{ tab=$t1; listing=999999 }; "cancel with t1 after t2 used -> $($r.code) $(Short $r.raw)"
$r = PostJ '/api/market/cancel' @{ tab=$t2; listing=999999 }; "cancel with t2 -> $($r.code) $(Short $r.raw)"
# concurrent tabs?
$a = New-TabToken; $b = New-TabToken
"claim a -> " + (PostJ '/api/claim' @{ tab=$a }).code
"claim b -> " + (PostJ '/api/claim' @{ tab=$b }).code
"cancel a -> " + (PostJ '/api/market/cancel' @{ tab=$a; listing=999999 }).code
"cancel b -> " + (PostJ '/api/market/cancel' @{ tab=$b; listing=999999 }).code
# a market GET with a fresh tab, then cancel on it
$c = New-TabToken
"GET market?tab=$c -> " + (GetJ "/api/market?tab=$c").code
$r = PostJ '/api/market/cancel' @{ tab=$c; listing=999999 }; "cancel with market-only tab c -> $($r.code) $(Short $r.raw)"
# all tab + page probing
$r = GetJ '/api/market?tab=all&page=1'; "GET market?tab=all&page=1 -> $($r.code) len=$($r.raw.Length)"
$r = GetJ "/api/market?tab=$a"; "GET market?tab=a -> $($r.code)"
