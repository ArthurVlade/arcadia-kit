$dir = "$PSScriptRoot"
$val = (Get-Content "$dir\arcadia_cookie.txt" -Raw).Trim()
for ($i=0; $i -lt 15; $i++) {
  $code = "ZZZZ" + [char](65 + ($i % 26)) + "QQ$i"
  $body = "{`"code`":`"$code`"}"
  Set-Content -Path "$dir\_c.json" -Value $body -Encoding ascii -NoNewline
  $out = curl.exe -s -w "|%{http_code}" -X POST "https://arcadia.idles.online/api/codes/redeem" -H "Cookie: $val" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$dir\_c.json" --max-time 30
  Write-Output "$i $code -> $out"
}
