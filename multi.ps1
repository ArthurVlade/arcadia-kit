[CmdletBinding()]
param(
  [int]$Loop = 0,            # 0 = run until stopped
  [int]$HoldSeconds = 60,
  [switch]$Fresh,            # sign in and mint new tab tokens before starting
  [string]$Email = ""        # start only this account (all enabled if empty)
)
# Runs every enabled account in accounts.json in its own bot.ps1 process.
#   .\multi.ps1                    start all enabled accounts
#   .\multi.ps1 -Email a@x.com     start only that account
#   .\multi.ps1 -Fresh             sign in again + new tab token (do this on the first run)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
. "$PSScriptRoot\accountlib.ps1"

$started = @()
foreach ($a in (Get-Accounts)) {
  if ($Email -ne "") {
    if ($a.email -ne $Email) { continue }
  } elseif (-not $a.enabled) { continue }

  $tag = Get-Tag $a.email
  $alive = @(Get-BotProcess $tag)
  if ($alive.Count -gt 0) {
    Write-Output "[$tag] already running pid=$($alive[0].ProcessId)"
    continue
  }
  $r = Start-Account -email $a.email -password $a.password -Loop $Loop -HoldSeconds $HoldSeconds -Fresh ([bool]$Fresh)
  if (-not $r) { Write-Output "[$tag] no cookie/tab yet - pass -Fresh to sign in first"; continue }
  $started += $r
  Write-Output "[$tag] started pid=$($r.pid)"
}
Write-Output "started $($started.Count) account(s)"
if ($Loop -gt 0) {
  foreach ($r in $started) { Wait-Process -Id $r.pid -Timeout 900 -ErrorAction SilentlyContinue }
}
