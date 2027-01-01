. "$PSScriptRoot\botlib.ps1"
$c = Sign-In 'Harismian21@gmail.com' 'VQJbYZabf9gRCnd'
if (-not $c) { "signin err: $($script:SignInError)"; exit 1 }
$t = New-TabToken
$r = "$PSScriptRoot\_probe.json"
$bf = "$PSScriptRoot\_probe_body.json"
[IO.File]::WriteAllText($bf, '{"tab":"' + $t + '"}')
& curl.exe -s -o $r -X POST "$Base/api/claim" -H "Cookie: $c" -H "Content-Type: application/json" -H "x-arcadia-lang: en" --data-binary "@$bf" --max-time 60 | Out-Null
$j = Get-Content $r -Raw | ConvertFrom-Json
$s = $j.save
"rev=$($j.rev) squad=$($s.squad -join ',') training=$($s.training -join ',') cre=$($s.creatures.Count) coins=$($s.coins) ropes=$($s.ropes),$($s.ropes2),$($s.ropes3) tamerXp=$($s.tamerXp)"
$s.creatures | Sort-Object { [int]$_.id } | ForEach-Object { '{0} r{1} s{2} l{3} {4} {5} xp{6} from={7}' -f $_.id,$_.rank,$_.stage,$_.level,$_.species,$_.name,$_.xp,$_.from }
"hunt=" + ($s.hunt | ConvertTo-Json -Compress)
"market=" + ($j.market | ConvertTo-Json -Compress -Depth 4)
"keys=" + (($s.PSObject.Properties.Name) -join ',')
