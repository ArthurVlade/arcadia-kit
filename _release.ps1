# Release every creature graded below S that is NOT in the squad, on every alt account.
# Grade is derived from save data: rank index >= 6 (S, SS, SSS) keeps the creature.
# Squad membership comes from the save's squad/training id lists.
param([switch]$DryRun)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
$f = "$env:TEMP\jl_rel.json"
function PostJ([string]$ck, [string]$path, $body) {
  Set-Content -LiteralPath $f -Value ($body | ConvertTo-Json -Compress) -Encoding ascii -NoNewline
  $raw = & curl.exe -s -w "|%{http_code}" -X POST "$Base$path" -H "Cookie: $ck" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$f" --max-time 60
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
function ErrOf($r) { if ($r.raw -match '"error":"([a-z_]+)"') { return "$($r.code) $($Matches[1])" }; if ($r.code -eq '200') { return '200 ok' }; return $r.code }
function GradeOf($c) {
  # save fields: rank (0..8) or pot/potential; fall back to rank index
  $rk = $null
  if ($null -ne $c.rank) { $rk = [int]$c.rank }
  if ($rk -eq $null) { return '?' }
  return @('F','E','D','C','B','A','S','SS','SSS')[$rk]
}
$accs = Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json
$alts = @($accs | Where-Object { $_.email -notlike 'Harismian21*' })
foreach ($alt in $alts) {
  $ck = Sign-In $alt.email $alt.password
  if (-not $ck) { "[$($alt.email)] signin failed: $script:SignInError"; continue }
  $t = New-TabToken
  $r = PostJ $ck '/api/claim' @{ tab = $t }
  if ($r.code -ne '200') { "[$($alt.email)] claim -> $(ErrOf $r)"; continue }
  $o = $r.raw | ConvertFrom-Json
  $s = $o.save
  $cre = @($s.creatures)
  $squad = @()
  foreach ($k in 'squad','training') { if ($s.$k) { $squad += @($s.$k) } }
  if ($s.squad -and $s.squad.ids) { $squad = @($s.squad.ids) }
  $squad = @($squad | ForEach-Object { [string]$_ } | Sort-Object -Unique)
  $below = @($cre | Where-Object { (GradeOf $_) -in @('F','E','D','C','B','A') -and ($squad -notcontains [string]$_.id) })
  "[$($alt.email)] cre=$($cre.Count) squad=[$($squad -join ',')] belowS-not-in-squad=$($below.Count)"
  if ($DryRun) { continue }
  $rel = 0; $fail = 0
  foreach ($c in $below) {
    $rr = PostJ $ck '/api/act' @{ tab = $t; action = @{ type = 'release'; id = $c.id } }
    if ($rr.code -eq '200') { $rel++ } else { $fail++; "   release #$($c.id) $(GradeOf $c) -> $(ErrOf $rr)" }
  }
  $r2 = PostJ $ck '/api/claim' @{ tab = $t }
  if ($r2.code -eq '200') { $o2 = $r2.raw | ConvertFrom-Json; "[$($alt.email)] released=$rel failed=$fail cre now=$(@($o2.save.creatures).Count)" }
  else { "[$($alt.email)] released=$rel failed=$fail (post-claim $(ErrOf $r2))" }
  Start-Sleep -Seconds 3
}
