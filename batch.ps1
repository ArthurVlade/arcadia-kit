$dir = "$PSScriptRoot"
$val = (Get-Content "$dir\arcadia_cookie.txt" -Raw).Trim()
$tab = (Get-Content "$dir\tab.txt" -Raw).Trim()
Set-Content -Path "$dir\_t.json" -Value "{`"tab`":`"$tab`"}" -Encoding ascii -NoNewline
function Call($path,$body) {
  curl.exe -s -o NUL -X POST "https://arcadia.idles.online/api/claim" -H "Cookie: $val" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$dir\_t.json" --max-time 30
  Set-Content -Path "$dir\_b.json" -Value $body -Encoding ascii -NoNewline
  $a = curl.exe -s -o "$dir\_a.json" -w "%{http_code}" -X POST "https://arcadia.idles.online$path" -H "Cookie: $val" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$dir\_b.json" --max-time 30
  $raw = Get-Content "$dir\_a.json" -Raw
  $e = ""
  try { $e = ($raw | ConvertFrom-Json).error } catch {}
  Write-Output "$path -> $a $e"
}
Call "/api/pass/levels" "{`"tab`":`"$tab`",`"n`":1}"
Call "/api/pass/claim" "{`"tab`":`"$tab`"}"
Call "/api/vip/collect" "{`"tab`":`"$tab`"}"
Call "/api/shop/ether" "{`"tab`":`"$tab`",`"action`":`"buy`",`"max`":1}"
Call "/api/offers/take" "{`"tab`":`"$tab`",`"i`":`"offer_hunter`",`"species`":1}"
Call "/api/pass/claim" "{`"tab`":`"$tab`",`"n`":5}"
