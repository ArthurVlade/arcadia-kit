Add-Type -AssemblyName System.Net.Http
$dir = "$PSScriptRoot"
$val = (Get-Content "$dir\arcadia_cookie.txt" -Raw).Trim()
$tab = (Get-Content "$dir\tab.txt" -Raw).Trim()
$u = "https://arcadia.idles.online"
$handler = New-Object System.Net.Http.HttpClientHandler
$client = New-Object System.Net.Http.HttpClient($handler)
$client.DefaultRequestHeaders.TryAddWithoutValidation("Cookie", $val) | Out-Null
$client.DefaultRequestHeaders.TryAddWithoutValidation("x-arcadia-lang", "en") | Out-Null
$tjson = "{`"tab`":`"$tab`"}"
$c = New-Object System.Net.Http.StringContent($tjson, [System.Text.Encoding]::UTF8, "application/json")
$r = $client.PostAsync("$u/api/claim", $c).Result
"claim status=$($r.StatusCode)"
$body = "{`"tab`":`"$tab`",`"listing`":3387}"
$tasks = @()
for ($i=0; $i -lt 3; $i++) {
  $c2 = New-Object System.Net.Http.StringContent($body, [System.Text.Encoding]::UTF8, "application/json")
  $tasks += $client.PostAsync("$u/api/market/buy", $c2)
}
[System.Threading.Tasks.Task]::WaitAll($tasks)
foreach ($t in $tasks) { $txt = $t.Result.Content.ReadAsStringAsync().Result; "$($t.Result.StatusCode) len=$($txt.Length) $(if ($txt.Length -gt 150) { $txt.Substring(0,150) } else { $txt })" }
