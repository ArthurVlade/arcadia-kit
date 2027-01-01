$dir = "$PSScriptRoot"
$val = (Get-Content "$dir\arcadia_cookie.txt" -Raw).Trim()
$tab = (Get-Content "$dir\tab.txt" -Raw).Trim()
Set-Content -Path "$dir\_t.json" -Value "{`"tab`":`"$tab`"}" -Encoding ascii -NoNewline
Set-Content -Path "$dir\_b.json" -Value "{`"tab`":`"$tab`",`"action`":`"advance`"}" -Encoding ascii -NoNewline
for ($i=0; $i -lt 4; $i++) {
  $c = curl.exe -s -o NUL -w "%{http_code}" -X POST "https://arcadia.idles.online/api/claim" -H "Cookie: $val" -H "Content-Type: application/json" --data-binary "@$dir\_t.json" --max-time 30
  $r = curl.exe -s -o "$dir\_a.json" -w "%{http_code}" -X POST "https://arcadia.idles.online/api/act" -H "Cookie: $val" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$dir\_b.json" --max-time 30
  $raw = Get-Content "$dir\_a.json" -Raw; $e=""; if ($raw -match '"error":"([a-z_]+)"') { $e=$Matches[1] }
  "$i claim=$c act=$r err=$e"
}
