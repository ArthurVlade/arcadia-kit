# Starts one hidden bot.ps1 process per enabled account in accounts.json.
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"

function Start-Account([string]$email, [string]$password, [int]$Loop = 0, [int]$HoldSeconds = 60, [bool]$Fresh = $true, [int]$KeepAliveSeconds = 300) {
  $root = $script:Root
  $tag = Get-Tag $email
  foreach ($d in @("cookies","tabs","logs")) {
    $dp = Join-Path $root $d
    if (-not (Test-Path -LiteralPath $dp)) { New-Item -ItemType Directory -Path $dp -Force | Out-Null }
  }
  $ck = Join-Path $root "cookies\$tag.txt"
  $tb = Join-Path $root "tabs\$tag.txt"
  $lg = Join-Path $root "logs\$tag.log"
  if (-not $Fresh -and (-not (Test-Path -LiteralPath $ck) -or -not (Test-Path -LiteralPath $tb))) { return $null }
  $stop = Join-Path $root "stop_$tag.txt"
  Remove-Item -LiteralPath $stop -Force -ErrorAction SilentlyContinue
  $so = Join-Path $root "logs\$tag.out.txt"
  $se = Join-Path $root "logs\$tag.err.txt"
  foreach ($f in @($so,$se)) { if (Test-Path -LiteralPath $f) { [System.IO.File]::WriteAllText($f, "", (New-Object System.Text.UTF8Encoding($false))) } }

  $px = ""
  foreach ($acc in @(Get-Accounts)) {
    if ($acc.email.ToLower() -eq $email.ToLower() -and ($acc.PSObject.Properties.Name -contains 'proxy') -and $acc.proxy) { $px = [string]$acc.proxy }
  }
  # Sign-In honours $script:Proxy (botlib.ps1 Curl-Args)
  $script:Proxy = $px
  if ($Fresh) {
    $ckNew = Sign-In $email $password
    if (-not $ckNew) { throw "sign-in failed for ${email}: $($script:SignInError)" }
    Set-Content -LiteralPath $ck -Value $ckNew -Encoding ascii -NoNewline
  }
  $a = @('-NoProfile','-ExecutionPolicy','Bypass','-File', (Join-Path $root 'bot.ps1'),
         '-CookieFile',$ck,'-TabFile',$tb,'-LogFile',$lg,
         '-Loop',$Loop,'-HoldSeconds',$HoldSeconds,'-Tag',$tag,'-KeepAlive',
         '-KeepAliveSeconds',$KeepAliveSeconds)
  if ($px) { $a += @('-Proxy',$px) }
  # Cookie was just written above, so the bot only needs a fresh tab token (no second sign-in).
  if ($Fresh) { $a += @('-FreshTab') }
  $p = Start-Process -FilePath "powershell.exe" -ArgumentList $a -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput $so -RedirectStandardError $se
  return [pscustomobject]@{ tag=$tag; pid=$p.Id; email=$email }
}

function Get-Accounts {
  $f = Join-Path $script:Root 'accounts.json'
  if (-not (Test-Path -LiteralPath $f)) { return @() }
  return (Get-Content -LiteralPath $f -Raw | ConvertFrom-Json)
}

function Save-Accounts($list) {
  $f = Join-Path $script:Root 'accounts.json'
  $json = ConvertTo-Json -InputObject @($list) -Depth 6
  [System.IO.File]::WriteAllText($f, $json, (New-Object System.Text.UTF8Encoding($false)))
}

# A bot process for this tag is alive?
function Get-BotProcess([string]$tag) {
  # bot.ps1 is launched with -Tag <tag>; match on that argument.
  $procs = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -and ($_.CommandLine -match 'bot\.ps1') -and ($_.CommandLine -match ("-Tag\s+" + [regex]::Escape($tag) + "(\s|$)")) }
  return @($procs)
}

# One scan for all bots: hashtable tag -> pid (0 if unknown).
function Get-BotProcessMap {
  $map = @{}
  $procs = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -Property ProcessId,CommandLine
  foreach ($p in @($procs)) {
    $cl = $p.CommandLine
    if (-not $cl -or $cl -notmatch 'bot\.ps1') { continue }
    $m = [regex]::Match($cl, '-Tag\s+("[^"]+"|\S+)')
    if (-not $m.Success) { continue }
    $t = $m.Groups[1].Value.Trim('"')
    if (-not $map.ContainsKey($t)) { $map[$t] = [int]$p.ProcessId }
  }
  return $map
}

# One-shot sign-in + claim for an account (own scratch files, optional proxy).
# Returns @{ ok; cookie; tab; env; error }.
function Connect-Account([string]$email, [string]$password, [string]$proxy = "") {
  $oldProxy = $script:Proxy
  $script:Proxy = $proxy
  $u = [Guid]::NewGuid().ToString('N')
  $ckf = Join-Path $env:TEMP "arcadia_xfer_ck_$u.txt"
  $res = @{ ok=$false; cookie=""; tab=""; env=$null; error="" }
  try {
    $ck = ""
    for ($try = 0; $try -lt 4; $try++) {
      $ck = Sign-In $email $password $ckf
      if ($ck) { break }
      if (([string]$script:SignInError) -match 'Too many') { Start-Sleep -Seconds (6 + 4 * $try) } else { break }
    }
    if (-not $ck) { $res.error = "sign-in failed: $($script:SignInError)"; return $res }
    $res.cookie = $ck
    $tab = New-TabToken
    $res.tab = $tab
    $j = Xfer-Call $ck $tab "POST" "/api/claim" @{ tab=$tab }
    if (-not $j.ok) { $res.error = "claim " + $j.error; return $res }
    $res.env = $j.json
    $res.ok = $true
    return $res
  } catch {
    $res.error = $_.Exception.Message
    return $res
  } finally {
    $script:Proxy = $oldProxy
    Remove-Item -LiteralPath $ckf -Force -ErrorAction SilentlyContinue
  }
}

# curl POST/GET with JSON body; returns @{ ok; code; json; raw; error }.
function Xfer-Call([string]$ck, [string]$tab, [string]$method, [string]$path, $body = $null) {
  $u = [Guid]::NewGuid().ToString('N')
  $bf = Join-Path $env:TEMP "xfer_b_$u.json"
  $of = Join-Path $env:TEMP "xfer_o_$u.json"
  $out = @{ ok=$false; code=0; json=$null; raw=""; error="" }
  try {
    $a = @('-s','-o',$of,'-w','%{http_code}','-X',$method)
    if ($method -eq 'POST') {
      Set-Content -LiteralPath $bf -Value ($body | ConvertTo-Json -Depth 10 -Compress) -Encoding ascii -NoNewline
      $a += @('-H','Content-Type: application/json','--data-binary',"@$bf")
    }
    $a += @('-H',"Cookie: $ck",'-H','x-arcadia-lang: en','--max-time','60')
    $a += @("$Base$path")
    $code = & curl.exe @(Curl-Args $a)
    $raw = Get-Content -LiteralPath $of -Raw -ErrorAction SilentlyContinue
    $out.code = [int]$code
    $out.raw = $raw
    if ($raw) { try { $out.json = ($raw | ConvertFrom-Json) } catch { } }
    if ($out.code -eq 200) { $out.ok = $true }
    else { $out.error = "http=$($out.code) $raw" }
    return $out
  } finally {
    Remove-Item -LiteralPath $bf,$of -Force -ErrorAction SilentlyContinue
  }
}

# Tamer level from tamerXp (matches the game: level L needs O(L) xp).
function Get-TamerLevel([double]$xp) {
  $l = 1
  $n = [Math]::Max(0, [Math]::Floor($xp))
  while ($n -ge (Get-TamerXpFor ($l + 1))) { $l++ }
  return $l
}
function Get-TamerXpFor([int]$lv) {
  $d = { param($e) [Math]::Round(10 * ($e - 1) + 78 * [Math]::Pow(($e - 1) / 4, 5.7)) }
  if ($lv -le 10) { return (& $d $lv) }
  $sum = { param($x) $x * ($x + 1) * (2 * $x + 1) / 6 }
  return (& $d 10) + [Math]::Round(30 * ((& $sum ($lv - 1)) - (& $sum 9)) + 1000 * ($lv - 10))
}

# Re-take the account's live tab (claim + sync) after a 409 other_tab.
function Xfer-TakeTab($ck, [string]$tab) {
  [void](Xfer-Call $ck $tab "POST" "/api/claim" @{ tab=$tab })
  return (Xfer-Call $ck $tab "POST" "/api/sync" @{ tab=$tab })
}

# Market call that survives a running bot on the same account: on other_tab/409
# re-claim the tab and retry.
function Xfer-Market($ck, [string]$tab, [string]$path, $body = $null, [int]$Tries = 6) {
  $r = $null
  for ($i = 0; $i -lt $Tries; $i++) {
    $r = Xfer-Call $ck $tab "POST" $path $body
    $e = Xfer-Err $r
    if (-not $e) { return $r }
    if ($e -notmatch 'other_tab' -and [int]$r.code -ne 409) { return $r }
    Start-Sleep -Milliseconds (300 + 250 * $i)
    [void](Xfer-TakeTab $ck $tab)
  }
  return $r
}

function Xfer-Err($j) {
  if ($j -and $j.json -and ($j.json.PSObject.Properties.Name -contains 'error') -and $j.json.error) { return [string]$j.json.error }
  if ($j -and $j.raw -and ($j.raw -match '"error":"([^"]+)"')) { return $Matches[1] }
  if ($j -and -not $j.ok) { return $j.error }
  return ""
}

function Xfer-Save($ck, [string]$tab) {
  $j = Xfer-Market $ck $tab "/api/sync" @{ tab=$tab }
  if ($j.json -and ($j.json.PSObject.Properties.Name -contains 'save') -and $j.json.save) { return $j.json.save }
  return $j.json
}

# move coins from A to B through the market: A lists an unlocked creature for the price,
# B buys it. A 7% market fee is taken from the seller, so B receives slightly less than listed.
# Returns a one-line result message.
# NOTE: listing prices are paid in "ether" (capped at 1e9, min 1000*(rank+1)^2*stage);
# the market takes a 7% fee from the seller. Tamer level must be >= 10.
function Transfer-Coins($fromEmail, $fromPassword, $fromProxy, $toEmail, $toPassword, $toProxy, [int]$creatureId, [int64]$amount) {
  if ($amount -lt 1000 -or $amount -gt 1000000000) { return "transfer failed: amount must be 1000..1000000000 ether per listing" }
  $a = Connect-Account $fromEmail $fromPassword $fromProxy
  if (-not $a.ok) { return "transfer failed (seller): $($a.error)" }
  $b = Connect-Account $toEmail $toPassword $toProxy
  if (-not $b.ok) { return "transfer failed (buyer): $($b.error)" }

  $sa = Xfer-Save $a.cookie $a.tab
  if (-not $sa) { return "transfer failed: could not read seller save" }
  $c = @($sa.creatures | Where-Object { [int]$_.id -eq $creatureId })
  if ($c.Count -lt 1) {
    # a creature's id changes when it comes back from the market, so a caller holding an
    # older snapshot id can miss it: any unlocked non-squad creature works as the carrier
    $c = @($sa.creatures | Where-Object { $_.locked -ne $true -and (@($sa.squad) -notcontains $_.id) } | Select-Object -First 1)
    if ($c.Count -lt 1) { return "transfer failed: seller has no unlocked creature to list as the carrier" }
    $creatureId = [int]$c[0].id
  }
  $c = $c[0]
  if ($c.locked) { return "transfer failed: creature#$creatureId is locked" }
  if (@($sa.squad) -contains $creatureId) { return "transfer failed: creature#$creatureId is in the squad" }
  $cuid = [string]$c.uid

  $list = Xfer-Market $a.cookie $a.tab "/api/market/list" @{ tab=$a.tab; id=$creatureId; currency="ether"; price=[int64]$amount }
  if ($list.code -eq 200 -and -not ($list.PSObject.Properties.Name -contains 'ok' -and $list.ok)) { $list.ok = $true }
  $le = Xfer-Err $list
  if ($le) { return "transfer failed: market/list -> $le" }

  # find the listing the seller just created (cancelled/sold listings stay in "mine",
  # and a creature's id changes when it returns from the market -> match active by uid)
  $mk = Xfer-Call $a.cookie $a.tab "GET" ("/api/market?tab=" + $a.tab)
  $listing = $null
  if ($mk.json) {
    $mine = @()
    if ($mk.json.PSObject.Properties.Name -contains 'mine') { $mine = @($mk.json.mine) }
    if ($mk.json.PSObject.Properties.Name -contains 'forSale') { $mine += @($mk.json.forSale | Where-Object { $_.mine }) }
    foreach ($m in $mine) {
      if (-not $m) { continue }
      if ($m.PSObject.Properties.Name -contains 'status' -and [string]$m.status -ne 'active') { continue }
      if ($cuid -and $m.creature -and [string]$m.creature.uid -eq $cuid) { $listing = $m; break }
      if ($cuid -and [string]$m.uid -eq $cuid) { $listing = $m; break }
      if (-not $cuid -and ([int]$m.id -eq $creatureId -or ($m.creature -and [int]$m.creature.id -eq $creatureId))) { $listing = $m; break }
    }
  }
  if (-not $listing) { return "transfer failed: listing not found after market/list" }
  $lid = $null
  foreach ($k in @('id','listing','key')) {
    if ($listing.PSObject.Properties.Name -contains $k -and $listing.$k) { $lid = $listing.$k; break }
  }
  if (-not $lid) { return "transfer failed: listing has no id" }

  $buy = Xfer-Market $b.cookie $b.tab "/api/market/buy" @{ tab=$b.tab; listing=$lid }
  $be = Xfer-Err $buy
  if ($be) { return "transfer failed: market/buy -> $be" }

  $sa2 = Xfer-Save $a.cookie $a.tab
  $sb2 = Xfer-Save $b.cookie $b.tab
  $got = 0
  if ($sb2 -and $sb2.stats) { $got = [int64]$sb2.stats.ether }
  $left = 0
  if ($sa2 -and $sa2.stats) { $left = [int64]$sa2.stats.ether }
  return ("transfer ok: listed {0} ether creature#{1} -> buyer now has {2} ether, seller has {3} ether" -f $amount, $creatureId, $got, $left)
}

function Stop-Account([string]$tag) {
  # stop file first (graceful path), then kill the bot right away so it stops instantly
  $stop = Join-Path $script:Root "stop_$tag.txt"
  Set-Content -LiteralPath $stop -Value "stop" -Encoding ascii -NoNewline
  foreach ($p in @(Get-BotProcess $tag)) {
    if ($p -and $p.ProcessId) { try { Stop-Process -Id ([int]$p.ProcessId) -Force -ErrorAction SilentlyContinue } catch { } }
  }
}
# Buy the market listing closest to -targetPrice from a seller (display name).
# Walks the whole market, then picks the buyer with the least coins/ether that can pay.
# Returns a one-line result message.
function Buy-From-Seller([string]$sellerName, [int64]$targetPrice, [int64]$maxPrice = 0, [string]$currency = "") {
  $accs = @(Get-Accounts | Where-Object { $_.enabled -ne $false })
  if ($accs.Count -lt 1) { return "buy failed: no enabled accounts" }
  $sess = New-Object System.Collections.ArrayList
  foreach ($acc in $accs) {
    if ($sess.Count -gt 0) { Start-Sleep -Milliseconds 1500 }
    $r = Connect-Account $acc.email $acc.password ([string]$acc.proxy)
    if (-not $r.ok) { continue }
    $me = Xfer-Call $r.cookie $r.tab "GET" "/api/me"
    $nick = ""
    if ($me.json -and ($me.json.PSObject.Properties.Name -contains 'nickname')) { $nick = [string]$me.json.nickname }
    $sv = $r.env.save
    $eth = 0; $cry = 0; $lv = 0
    if ($sv) {
      if ($sv.PSObject.Properties.Name -contains 'crystals') { $cry = [int64]$sv.crystals }
      if ($sv.stats -and ($sv.stats.PSObject.Properties.Name -contains 'ether')) { $eth = [int64]$sv.stats.ether }
      if ($sv.PSObject.Properties.Name -contains 'tamerXp') { $lv = Get-TamerLevel ([double]$sv.tamerXp) }
    }
    [void]$sess.Add(@{ email=$acc.email; tag=(Get-Tag $acc.email); cookie=$r.cookie; tab=$r.tab; nick=$nick; eth=$eth; cry=$cry; lv=$lv })
  }
  if ($sess.Count -lt 1) { return "buy failed: could not sign in to any account" }

  $probe = $sess[0]
  $mq = "/api/market?tab=" + $probe.tab
  $mk = Xfer-Call $probe.cookie $probe.tab "GET" $mq
  if (-not $mk.ok -or -not $mk.json) { return ("buy failed: market " + (Xfer-Err $mk)) }
  $m = $mk.json
  $seen = New-Object 'System.Collections.Generic.HashSet[long]'
  $hits = New-Object System.Collections.ArrayList
  $total = 0
  if ($m.PSObject.Properties.Name -contains 'total') { $total = [int]$m.total }
  $at = $m.at
  $offset = 0
  $pages = 0
  while ($true) {
    $fs = @()
    if ($m.PSObject.Properties.Name -contains 'forSale') { $fs = @($m.forSale) }
    $rows = @($fs)
    if ($pages -eq 0 -and ($m.PSObject.Properties.Name -contains 'mine')) { $rows += @($m.mine) }
    foreach ($x in $rows) {
      if ($null -eq $x) { continue }
      $id = [long]$x.id
      if ($id -le 0) { continue }
      if (-not $seen.Add($id)) { continue }
      if (([string]$x.seller) -ieq $sellerName) { [void]$hits.Add($x) }
    }
    $pages++
    if ($seen.Count -ge $total -or @($fs).Count -eq 0 -or $pages -ge 80) { break }
    $next = $offset + [Math]::Max(1, @($fs).Count - 12)
    $p = Xfer-Call $probe.cookie $probe.tab "GET" ($mq + "&at=" + $at + "&offset=$next")
    if (-not $p.ok -or -not $p.json) { break }
    $m = $p.json
    $offset = $next
    if ($m.PSObject.Properties.Name -contains 'total') { $total = [int]$m.total }
  }
  if ($hits.Count -lt 1) { return ("buy failed: no active listings from '{0}' (scanned {1} of {2} in {3} pages)" -f $sellerName, $seen.Count, $total, $pages) }

  $best = $null
  $bestD = [double]::MaxValue
  foreach ($h in $hits) {
    if ($h.status -and ([string]$h.status -ne 'active')) { continue }
    if ($maxPrice -gt 0 -and [int64]$h.price -gt $maxPrice) { continue }
    if ($currency -and ([string]$h.currency -ne $currency)) { continue }
    $d = [Math]::Abs([double]$h.price - [double]$targetPrice)
    if ($d -lt $bestD -or ($d -eq $bestD -and [int64]$h.price -lt [int64]$best.price)) { $best = $h; $bestD = $d }
  }
  if (-not $best) { return ("buy failed: {0} listing(s) from '{1}' but none matched max/currency" -f $hits.Count, $sellerName) }

  $price = [int64]$best.price
  $cur = [string]$best.currency
  $buyers = @()
  $lowLv = @()
  foreach ($s in $sess) {
    if ($s.nick -and ($s.nick -ieq $sellerName)) { continue }
    $b = 0
    if ($cur -eq 'crystals') { $b = [int64]$s.cry } else { $b = [int64]$s.eth }
    if ($b -lt $price) { continue }
    if ([int]$s.lv -lt 10) { $lowLv += $s.tag; continue }
    $buyers += @{ s=$s; bal=$b }
  }
  if ($buyers.Count -lt 1) {
    $extra = ""
    if ($lowLv.Count -gt 0) { $extra = " (tamer level < 10: " + ($lowLv -join ', ') + ")" }
    return ("buy failed: no account can afford {0} {1} (listing {2} from {3}){4}" -f $price, $cur, $best.id, $sellerName, $extra)
  }
  $pick = @($buyers | Sort-Object { $_.bal })[0]
  $by = $pick.s

  $buy = Xfer-Market $by.cookie $by.tab "/api/market/buy" @{ tab=$by.tab; listing=[long]$best.id }
  $be = Xfer-Err $buy
  if ($be) { return ("buy failed: market/buy -> " + $be) }
  $sv2 = Xfer-Save $by.cookie $by.tab
  $after = ""
  if ($sv2) {
    if ($cur -eq 'crystals') { $after = "crystals " + [string]$sv2.crystals }
    elseif ($sv2.stats) { $after = "ether " + [string]$sv2.stats.ether }
  }
  return ("buy ok: [{0}] bought listing {1} for {2} {3} from {4}; buyer now has {5}" -f $by.tag, $best.id, $price, $cur, $sellerName, $after)
}

