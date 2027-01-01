param([string]$method="POST",[string]$path,[string]$body="",[string]$cookiefile="$PSScriptRoot\arcadia_cookie.txt")
$dir = "$PSScriptRoot"
$val = (Get-Content $cookiefile -Raw).Trim()
$url = $path
if (-not $path.StartsWith("http")) { $url = "https://arcadia.idles.online" + $path }
if ($method -eq "GET") {
  $out = curl.exe -s -w "`n%{http_code}" $url -H "Cookie: $val" -H "x-arcadia-lang: en" --max-time 60
} else {
  $b = "$dir\_body.json"
  Set-Content -Path $b -Value $body -Encoding ascii -NoNewline
  $out = curl.exe -s -w "`n%{http_code}" -X $method $url -H "Cookie: $val" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$b" --max-time 60
}
$lines = $out -split "`n"
$code = $lines[-1]
$resp = ($lines[0..($lines.Length-2)] -join "`n")
Write-Output $code
Write-Output $resp
