param([string]$path,[string]$body)
$dir = "$PSScriptRoot"
$val = (Get-Content "$dir\arcadia_cookie.txt" -Raw).Trim()
$tab = (Get-Content "$dir\tab.txt" -Raw).Trim()
Set-Content -Path "$dir\_t.json" -Value "{`"tab`":`"$tab`"}" -Encoding ascii -NoNewline
$c = curl.exe -s -o NUL -w "%{http_code}" -X POST "https://arcadia.idles.online/api/claim" -H "Cookie: $val" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$dir\_t.json" --max-time 60
Set-Content -Path "$dir\_b.json" -Value $body -Encoding ascii -NoNewline
$out = curl.exe -s -w "`n%{http_code}" -X POST "https://arcadia.idles.online$path" -H "Cookie: $val" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$dir\_b.json" --max-time 60
Write-Output "claim=$c"
Write-Output $out
