param([string]$path, [string]$body, [int]$n = 6, [int]$tries = 5)
Add-Type -AssemblyName System.Net.Http
$dir = "$PSScriptRoot"
$val = (Get-Content "$dir\arcadia_cookie.txt" -Raw).Trim()
$tab = (Get-Content "$dir\tab.txt" -Raw).Trim()
$u = "https://arcadia.idles.online"
$handler = New-Object System.Net.Http.HttpClientHandler; $handler.UseCookies = $false; $client = New-Object System.Net.Http.HttpClient($handler)
$client.DefaultRequestHeaders.TryAddWithoutValidation("Cookie", $val) | Out-Null
$client.DefaultRequestHeaders.TryAddWithoutValidation("x-arcadia-lang", "en") | Out-Null
$tjson = "{`"tab`":`"$tab`"}"
for ($t=1; $t -le $tries; $t++) {
  $content = New-Object System.Net.Http.StringContent($tjson, [System.Text.Encoding]::UTF8, "application/json")
  $r = $client.PostAsync("$u/api/claim", $content).Result
  if (-not $r.IsSuccessStatusCode) { Start-Sleep -Milliseconds 300; continue }
  $tasks = @()
  for ($i=0; $i -lt $n; $i++) {
    $c2 = New-Object System.Net.Http.StringContent($body, [System.Text.Encoding]::UTF8, "application/json")
    $tasks += $client.PostAsync("$u$path", $c2)
  }
  [System.Threading.Tasks.Task]::WaitAll($tasks)
  $res = $tasks | ForEach-Object { $_.Result.Content.ReadAsStringAsync().Result }
  $bt = ($res | Where-Object { $_ -match 'bad_tab' }).Count
  Write-Output "try$t ok=$($n-$bt)/$n"
  if ($bt -lt $n) { break }
  Start-Sleep -Milliseconds 400
}
$res | ForEach-Object { if ($_ -match '"error":"([a-z_]+)"') { "err=" + $Matches[1] } elseif ($_ -match '"result":(\{[^{}]*\}|"[^"]*"|\d+)') { "result=" + $Matches[1] } else { "len=" + $_.Length + " " + $_.Substring(0,[Math]::Min(100,$_.Length)) } }


