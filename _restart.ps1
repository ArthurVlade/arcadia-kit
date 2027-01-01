. "C:\Users\Avalon\Desktop\arcadia-exploit-kit\accountlib.ps1"
$n=0
foreach($a in @(Get-Accounts)){
  if(-not $a.enabled){ continue }
  try { $r = Start-Account -email $a.email -password $a.password -Loop 0 -HoldSeconds 60 -Fresh $true; "started $($r.tag) pid=$($r.pid)"; $n++ }
  catch { "FAIL $($a.email): $($_.Exception.Message)" }
}
"total=$n"
