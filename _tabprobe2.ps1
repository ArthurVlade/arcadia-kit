# Probe: which tab token does /api/claim accept for the main account?
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
function Call([string]$ck, [string]$path, [string]$json) {
  $a = @('-s', '-w', '|%{http_code}', '-X', 'POST', "$Base$path", '-H', "Cookie: $ck", '-H', 'x-arcadia-lang: en', '-H', 'Content-Type: application/json', '--data-binary', $json)
  $raw = & curl.exe @a --max-time 60
  $txt = $raw -join ' '; $i = $txt.LastIndexOf('|')
  return @{ code = $txt.Substring($i + 1); raw = $txt.Substring(0, $i) }
}
function ErrOf($r) { if ($r.raw -match '"error":"([a-z_]+)"') { return "$($r.code) $($Matches[1])" } elseif ($r.code -eq '200') { return '200 ok' } else { return $r.code + ' ' + ($r.raw -replace '\s+',' ') } }
$accs = Get-Content -Raw "$PSScriptRoot\accounts.json" | ConvertFrom-Json
$main = $accs | Where-Object { $_.email -like 'Harismian21*' } | Select-Object -First 1
$ckM = Sign-In $main.email $main.password
"signin: " + ($(if ($ckM) { 'ok' } else { $script:SignInError }))
if (-not $ckM) { exit 1 }
"signin w/ -FreshTab: " + ($(if (Sign-In $main.email $main.password -FreshTab) { 'ok' } else { $script:SignInError }))
$tOld = (Get-Content -LiteralPath "$PSScriptRoot\tabs\Harismian21.txt" -Raw -ErrorAction SilentlyContinue)
if ($tOld) { "stored tab $($tOld.Trim()) -> " + (ErrOf (Call $ckM '/api/claim' ('{"tab":"' + $tOld.Trim() + '"}')) | ForEach-Object { $_ }) }
Start-Sleep -Seconds 3
$tNew = New-TabToken
$r = Call $ckM '/api/claim' ('{"tab":"' + $tNew + '"}')
"new  tab $tNew -> " + (ErrOf $r)
if ($r.code -eq '200') { $o = $r.raw | ConvertFrom-Json; $s = $o.save; "main: ex=$($s.ex) crystals=$($s.crystals) cre=$($s.creatures.Count) rev=$($o.rev) result=$($o.result | ConvertTo-Json -Compress -Depth 4)" }
