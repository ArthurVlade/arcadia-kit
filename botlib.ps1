# Shared helpers for the arcadia bot (dot-sourced by bot.ps1, gui.ps1).
# One bot process per account: own cookie, own tab token, own log.

$ErrorActionPreference = "Stop"
$Base = "https://arcadia.idles.online"
$script:Root = $PSScriptRoot

# Account email -> tag used for cookies\<tag>.txt, tabs\<tag>.txt, logs\<tag>.log, stop_<tag>.txt
function Get-Tag([string]$email) { return (($email -split "@")[0] -replace '[^A-Za-z0-9_.-]','_') }

function New-TabToken {
  return (-join ((0..23) | ForEach-Object { '{0:x}' -f (Get-Random -Max 16) }))
}

# Run curl.exe with optional proxy (-x) when $script:Proxy is set (per-account proxy).
function Curl-Args([string[]]$a) {
  $px = ""
  if ($script:Proxy) { $px = [string]$script:Proxy }
  elseif ($script:ProxyUrl) { $px = [string]$script:ProxyUrl }
  if ($px) { return @('-x', $px) + $a }
  return @($a)
}

# Probe the proxy URL by fetching /api/me through it. Returns $null on success, else an error string.
function Test-Proxy([string]$proxy) {
  $px = @()
  if ($proxy) { $px = @('-x', $proxy.Trim()) }
  $code = ""
  try { $code = (& curl.exe @($px + @('-s','-o','NUL','-w','%{http_code}','--max-time','15',"$Base/api/me")) 2>$null | Out-String).Trim() } catch { $code = "" }
  if (-not $code -or $code -eq '000') { return "proxy unreachable" }
  return $null
}

function Sign-In([string]$em, [string]$pw) {
  # POST /api/auth/sign-in/email -> Set-Cookie: __Secure-better-auth.session_token=...
  # Per-call temp files: bots sign in at the same time, and a shared header file made each
  # call delete the others' Set-Cookie, handing several accounts the same session token.
  $u = [Guid]::NewGuid().ToString('N')
  $bf = "$env:TEMP\arcadia_signin_body_$u.json"; $hf = "$env:TEMP\arcadia_signin_hdr_$u.txt"
  $of = "$env:TEMP\arcadia_signin_out_$u.json"
  Set-Content -LiteralPath $bf -Value (@{ email=$em; password=$pw } | ConvertTo-Json -Compress) -Encoding ascii -NoNewline
  Remove-Item -LiteralPath $hf -Force -ErrorAction SilentlyContinue
  curl.exe @(Curl-Args @('-s','-D',$hf,'-o',$of,'-X','POST',"$Base/api/auth/sign-in/email",'-H','Content-Type: application/json','-H','x-arcadia-lang: en','--data-binary',"@$bf",'--max-time','60')) | Out-Null
  $sc = (Get-Content -LiteralPath $hf -ErrorAction SilentlyContinue | Where-Object { $_ -match '^Set-Cookie:' } | Select-Object -First 1)
  $why = ""
  if (-not $sc) {
    $b = Get-Content -LiteralPath $of -Raw -ErrorAction SilentlyContinue
    $why = "no Set-Cookie"
    if ($b -and ($b -match '"message":"([^"]+)"')) { $why = $Matches[1] }
    elseif ($b -and ($b -match '"code":"([^"]+)"')) { $why = $Matches[1] }
  }
  Remove-Item -LiteralPath $bf,$hf,$of -Force -ErrorAction SilentlyContinue
  if (-not $sc) { $script:SignInError = $why; return $null }
  $ck = (($sc -replace '^Set-Cookie:\s*','' -split ';')[0]).Trim()
  # A token can be minted for the wrong account if the server mixes sessions up, so confirm
  # the cookie actually belongs to this email before it is used for a bot.
  $mf = "$env:TEMP\arcadia_signin_me_$u.json"
  & curl.exe @(Curl-Args @('-s','-o',$mf,'-H',"Cookie: $ck",'-H','x-arcadia-lang: en','--max-time','30',"$Base/api/me")) | Out-Null
  $me = Get-Content -LiteralPath $mf -Raw -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $mf -Force -ErrorAction SilentlyContinue
  $who = ""
  if ($me -and ($me -match '"email":"([^"]+)"')) { $who = $Matches[1] }
  if ($who -and ($who.ToLower() -ne $em.ToLower())) {
    $script:SignInError = "cookie belongs to $who, not $em"
    return $null
  }
  $script:SignInError = ""
  return $ck
}
