$dir = "$PSScriptRoot"
$val = (Get-Content "$dir\arcadia_cookie.txt" -Raw).Trim()
$tab = (Get-Content "$dir\tab.txt" -Raw).Trim()
Set-Content -Path "$dir\_t.json" -Value "{`"tab`":`"$tab`"}" -Encoding ascii -NoNewline
Set-Content -Path "$dir\_b.json" -Value "{`"tab`":`"$tab`",`"all`":true}" -Encoding ascii -NoNewline
$u = "https://arcadia.idles.online"
$out = & curl.exe -s -o "$dir\_o0.txt" -w "%{http_code}`n" -X POST "$u/api/claim" -H "Cookie: $val" -H "Content-Type: application/json" --data-binary "@$dir\_t.json" --next -s -o "$dir\_o1.txt" -w "%{http_code}`n" -X POST "$u/api/pass/claim" -H "Cookie: $val" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$dir\_b.json" --next -s -o "$dir\_o2.txt" -w "%{http_code}`n" -X POST "$u/api/pass/claim" -H "Cookie: $val" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$dir\_b.json" --next -s -o "$dir\_o3.txt" -w "%{http_code}`n" -X POST "$u/api/pass/claim" -H "Cookie: $val" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$dir\_b.json" --max-time 30
Write-Output "codes: $out"
1..3 | ForEach-Object { $raw = Get-Content "$dir\_o$_.txt" -Raw; $e=""; if ($raw -match '"error":"([a-z_]+)"') { $e=$Matches[1] }; $t=""; if ($raw -match '"taken":(\d+)') { $t=$Matches[1] }; "req$_ err=$e taken=$t len=$($raw.Length)" }
