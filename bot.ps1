param(
  [string]$CookieFile = "$PSScriptRoot\arcadia_cookie.txt",
  [string]$TabFile = "$PSScriptRoot\tab.txt",
  [string]$LogFile = "$PSScriptRoot\bot.log",
  [int]$Loop = 0,          # 0 = until bot.stop is present
  [int]$HoldSeconds = 60,  # seconds between hold cycles when no gate progress
  # Optional: sign in with email+password to /api/auth/sign-in/email, then rewrite CookieFile and
  # mint a fresh TabFile token. Lets accounts.json drive several bot processes without manual cookies.
  [string]$Email = "",
  [string]$Password = "",
  [string]$Tag = "",        # account tag (defaults to the tag derived from $Email)
  [string]$Proxy = "",      # per-account HTTP proxy, e.g. http://user:pass@host:port
  [switch]$FreshTab,        # always mint a new tab token (one tab per account)
  [switch]$KeepAlive,       # session-only mode: heartbeat the tab, never act for the player
  [int]$KeepAliveSeconds = 300  # seconds between heartbeats in -KeepAlive mode
)
. "$PSScriptRoot\botlib.ps1"
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
# Arcadia Idle automation bot: claim -> decide -> act.
# Mirrors the client formulas (i18n k(), tt(), Ve(), it(), E()) so decisions match the UI.

$StopFile = "$PSScriptRoot\bot.stop"
if (-not $Tag) {
  $Tag = "bot"
  if ($Email) { $Tag = Get-Tag $Email }
}
$tab = ""
$bodyFile = "$PSScriptRoot\_body_$Tag.json"
$outFile  = "$PSScriptRoot\_out_$Tag.json"
# optional per-account HTTP proxy: -Proxy wins, else accounts.json "proxy"; empty = direct.
# Must be resolved before Sign-In so the sign-in call also goes through the proxy.
$script:ProxyUrl = ""
if ($Proxy) { $script:ProxyUrl = $Proxy.Trim() }
if ((-not $script:ProxyUrl) -and $Tag) {
  $pj = Join-Path $PSScriptRoot 'accounts.json'
  if (Test-Path -LiteralPath $pj) {
    try {
      foreach ($a in @(Get-Content -LiteralPath $pj -Raw | ConvertFrom-Json)) {
        if ((Get-Tag $a.email) -eq $Tag -and ($a.PSObject.Properties.Name -contains 'proxy') -and $a.proxy) { $script:ProxyUrl = [string]$a.proxy }
      }
    } catch { }
  }
}
if ($Email) {
  $signed = Sign-In $Email $Password
  if (-not $signed) { Write-Output "sign-in failed for ${Email}: $($script:SignInError)"; exit 1 }
  Set-Content -LiteralPath $CookieFile -Value $signed -Encoding ascii -NoNewline
  $cd = Split-Path -Parent $CookieFile; if ($cd -and -not (Test-Path -LiteralPath $cd)) { New-Item -ItemType Directory -Path $cd -Force | Out-Null }
  $fresh = New-TabToken
  Set-Content -LiteralPath $TabFile -Value $fresh -Encoding ascii -NoNewline
  if (-not (Test-Path -LiteralPath $LogFile)) {
    $ld = Split-Path -Parent $LogFile
    if ($ld -and -not (Test-Path -LiteralPath $ld)) { New-Item -ItemType Directory -Path $ld -Force | Out-Null }
  }
  Add-Content -LiteralPath $LogFile -Value ("{0} sign-in ok email={1} tab={2}" -f (Get-Date -Format "HH:mm:ss"), $Email, $fresh) -Encoding ascii
}
if ($FreshTab -and -not $Email) { $fresh2 = New-TabToken; Set-Content -LiteralPath $TabFile -Value $fresh2 -Encoding ascii -NoNewline }
$ck  = (Get-Content -LiteralPath $CookieFile -Raw).Trim()
$tab = (Get-Content -LiteralPath $TabFile -Raw).Trim()

# ---------- tables (market-DA597cWX.js / i18n-IHbReQl5.js) ----------
$RoleMap = @{
  fox='attacker'; wolf='attacker'; armadillo='tank'; slime='tank'; spider='attacker'
  boar='tank'; bear='support'; dragon='caster'; owl='support'; yeti='tank'
  mushroom='support'; beetle='attacker'; wisp='support'; cactus='attacker'
  lynx='attacker'; ore='tank'
}
$RoleStats = @{
  tank     = @{ hp=2600; atk=70;  def=60; every=900;  crit=5;  dodge=3;  range=96 }
  attacker = @{ hp=1400; atk=110; def=15; every=1100; crit=15; dodge=8;  range=185 }
  caster   = @{ hp=1900; atk=130; def=10; every=1600; crit=8;  dodge=5;  range=190 }
  support  = @{ hp=1100; atk=30;  def=10; every=1500; crit=5;  dodge=10; range=320 }
}
$RankPct   = @(0, 0, 0, 0, 0, 3, 7, 12, 20)  # i18n ae = market o -> mult = (100 + ae[rank]) / 100
$RankMid   = @(15, 37, 52, 65, 75, 84, 91, 96, 99)  # he(rank): round((lo+hi)/2), default pot (rank 3 = 65)
$Traits    = @{ claws=8; hide=8; agile=8; robust=10; fury=15; furyBelow=30; scent=10; tracker=10; stunner=5; greedy=10; studious=10; inspiring=5 }
$StageMult = @(1.0, 2.0, 4.0)           # re (i18n) = market ie = [100,200,400]/100
$FinalMult = @(100, 110, 120)           # r (i18n) = market ae = [100,110,120]
$EvoLevel  = @(10, 30)                  # l = [10,30]: evolve when level >= l[stage-1]
# 1.05**m as produced by V8 (Node/Chrome) `**`, m = 0..41. Needed because neither exact rational
# arithmetic nor .NET Math.Pow reproduces V8's pow bits (1 ulp off at m=16,17,18,20..28,31..40).
$PowTable  = @(1, 1.05, 1.1025, 1.1576250000000001, 1.2155062500000002, 1.2762815625000004,
  1.3400956406250004, 1.4071004226562505, 1.477455443789063, 1.5513282159785162, 1.628894626777442,
  1.7103393581163142, 1.79585632602213, 1.8856491423232367, 1.9799315994393987, 2.0789281794113688,
  2.182874588381937, 2.292018317801034, 2.4066192336910857, 2.5269501953756404, 2.653297705144422,
  2.7859625904016436, 2.925260719921726, 3.0715237559178123, 3.225099943713703, 3.3863549408993885,
  3.555672687944358, 3.733456322341576, 3.920129138458655, 4.116135595381588, 4.321942375150668,
  4.538039493908201, 4.764941468603611, 5.003188542033792, 5.253347969135482, 5.5160153675922565,
  5.791816135971869, 6.081406942770463, 6.385477289908986, 6.704751154404436, 7.039988712124658)
$EvoCost   = @(0, 1500, 15000)          # Tt = [1500,15000]
# Market price (coins) of a finished creature.
# stage 3 + rank S/SS, form = (advanced form of that rank, legendary form):
# NOTE: the market currency literal for coins is "crystals", and a coins listing
# price must be 10..2000 (and no more than the creature's computed value).
$SellPrice = @{
  S  = @{ advanced=250000; legendary=350000 }
  SS = @{ advanced=500000; legendary=750000 }
}
$RopePrice = @(100, 500, 25000)
$RopeTamer = @(1, 10, 30)
# Target rope stock per tier (fiber, braided, royal). A tier is restocked when it hits 0.
$RopeTarget = @(1000, 500, 5)
# Training level caps (user rule): SSS trains up to 50; any other rank up to 44.
$TrainCapSSS = 50
$TrainCapOther = 44
$UpgBase   = @{ trade=500; workshop=600; training=600; camp=800; wagon=700; lab=700; nest=100000 }
$UpgDear   = @{ trade=1.5; workshop=1; training=1; camp=1.5; wagon=1.5; lab=0.5; nest=0 }
$UpgCap    = @{ trade=40; workshop=40; training=40; camp=240; wagon=40; lab=40; nest=25 }
$UpgNames  = @('training','workshop','camp','wagon','trade','lab')
$Zones     = @('slime','spider','wolf','boar','spider','bear','spider','wolf','owl','beetle','owl','dragon','wisp','slime','spider','mushroom','cactus','wisp','boar','bear','ore','lynx','yeti','dragon','armadillo','fox','wolf','beetle','yeti','ore')

# Season pass reward kinds per slot: index 0 = free side, 1 = premium side (pass-BWlxQNpb.js J[])
# 'creature' slots need a species choice, so they are claimed by hand rather than with {i,side}
$PassKind = @(
  @('ether','chest'),
  @('rope','drop'),
  @('drop','pure'),
  @('chest','ether'),
  @('pure','fruit'),
  @('ether','rope'),
  @('drop','chest'),
  @('pic','drop'),
  @('chest','pure'),
  @('chest','frame'),
  @('ether','chest'),
  @('rope','ether'),
  @('drop','rope'),
  @('pure','fruit'),
  @('creature','drop'),
  @('ether','chest'),
  @('rope','pure'),
  @('chest','bg'),
  @('drop','rope'),
  @('bg','chest'),
  @('ether','ether'),
  @('rope','pic'),
  @('drop','drop'),
  @('pure','pure'),
  @('chest','fruit'),
  @('ether','chest'),
  @('rope','rope'),
  @('chest','fruit'),
  @('drop','ether'),
  @('chest','chest'),
  @('ether','drop'),
  @('rope','fruit'),
  @('pure','pure'),
  @('drop','rope'),
  @('chest','creature'),
  @('ether','chest'),
  @('rope','drop'),
  @('pure','rope'),
  @('chest','chest'),
  @('title','charm')
)


function Log([string]$msg) {
  $msg = "[" + $Tag + "] " + $msg
  $line = "{0} {1}" -f (Get-Date -Format "HH:mm:ss"), $msg
  Add-Content -LiteralPath $LogFile -Value $line -Encoding ascii
  # stdout is best-effort only: with redirected output the parent pipe can be gone,
  # and a write failure there must never abort the bot.
  try { [Console]::Out.WriteLine($line) } catch { }
}

# Per-run state (one hashtable per bot instance; no script-scope globals so several
# accounts can run inside one process or separate processes).

function Init-Account([string]$cookie, [string]$tabId) {
  $script:ck = $cookie.Trim()
  $script:tab = $tabId.Trim()
  $scratch = @{}
  $script:StopFile = "$PSScriptRoot\bot.stop"
}

function Rnd([double]$min, [double]$max) { return (Get-Random -Minimum $min -Maximum $max) }
function Sleep-Rnd([double]$min, [double]$max) { Start-Sleep -Milliseconds ([int](Rnd $min $max)) }

function Post([string]$path, $obj) {
  $json = $obj | ConvertTo-Json -Depth 20 -Compress
  $bf = "$($script:bodyFile).$([Guid]::NewGuid().ToString('N')).tmp"
  $of = "$($script:outFile).$([Guid]::NewGuid().ToString('N')).tmp"
  Set-Content -LiteralPath $bf -Value $json -Encoding ascii -NoNewline
  $px = @(); if ($script:ProxyUrl) { $px = @('-x', $script:ProxyUrl) }
  $code = curl.exe -s -o $of -w "%{http_code}" -X POST ($Base + $path) @px `
    -H "Cookie: $($script:ck)" -H "Content-Type: application/json" -H "x-arcadia-lang: en" `
    --data-binary "@$bf" --max-time 60
  $raw = ""
  if (Test-Path -LiteralPath $of) { $raw = Get-Content -LiteralPath $of -Raw -Encoding utf8 }
  Remove-Item -LiteralPath $bf,$of -Force -ErrorAction SilentlyContinue
  return @{ code=[int]$code; raw=$raw }
}

function ParseJson($resp) {
  if (-not $resp -or [string]::IsNullOrWhiteSpace($resp.raw)) { return $null }
  try { return ($resp.raw | ConvertFrom-Json) } catch { return $null }
}

# Flatten {rev, save, hunt, ...} into save-with-rev so decision code sees one shape.
function Flatten($env) {
  if (-not $env) { return $null }
  if ($env.PSObject.Properties.Name -contains 'save' -and $env.save) {
    $s = $env.save
    if ($env.PSObject.Properties.Name -contains 'rev') {
      $s | Add-Member -NotePropertyName rev -NotePropertyValue $env.rev -Force
    }
    return $s
  }
  return $env
}

# Plain GET (market listings). Returns raw body text, or "" on failure.
function GetRaw([string]$path) {
  $of = "$($script:outFile).$([Guid]::NewGuid().ToString('N')).tmp"
  $px = @(); if ($script:ProxyUrl) { $px = @('-x', $script:ProxyUrl) }
  $code = curl.exe -s -o $of -w "%{http_code}" @px -H "Cookie: $($script:ck)" -H "x-arcadia-lang: en" --max-time 60 ($Base + $path)
  $raw = ""
  if (Test-Path -LiteralPath $of) { $raw = Get-Content -LiteralPath $of -Raw -Encoding utf8 }
  Remove-Item -LiteralPath $of -Force -ErrorAction SilentlyContinue
  if ([int]$code -ne 200) { Log ("get {0} -> http={1}" -f $path, $code); return "" }
  return $raw
}

# One market listing: POST /api/market/list {tab,id,currency,price} -> {ok:true} or {error}
function MarketList([int]$id, [string]$currency, [int]$price) {
  $r = Post "/api/market/list" @{ tab=$script:tab; id=$id; currency=$currency; price=$price }
  $envm = ParseJson $r
  $err = ""
  if ($envm -and ($envm.PSObject.Properties.Name -contains 'error')) { $err = [string]$envm.error }
  elseif ($r.raw -match '"error":"([^"]+)"') { $err = $Matches[1] }
  if (-not $err -and $r.code -ne 200) { $err = "http_$($r.code)" }
  Log ("market_list id={0} currency={1} price={2} -> http={3} err={4}" -f $id, $currency, $price, $r.code, $err)
  return $err
}

# Market listings of this account (GET /api/market?tab=...): {forSale:[...]; mine:[...]} or $null
# Buy a market listing: POST /api/market/buy {tab,listing} -> error text or ""
function MarketBuy($listing) {
  $r = Post "/api/market/buy" @{ tab=$script:tab; listing=$listing }
  $envm = ParseJson $r
  $err = ""
  if ($envm -and ($envm.PSObject.Properties.Name -contains 'error')) { $err = [string]$envm.error }
  elseif ($r.raw -match '"error":"([^"]+)"') { $err = $Matches[1] }
  if (-not $err -and $r.code -ne 200) { $err = "http_$($r.code)" }
  Log ("market_buy listing={0} -> http={1} err={2}" -f $listing, $r.code, $err)
  return $err
}

function MarketMine {
  $raw = GetRaw ("/api/market?tab=" + $script:tab)
  if (-not $raw) { return $null }
  try { return ($raw | ConvertFrom-Json) } catch { return $null }
}

function Claim {
  $r = Post "/api/claim" @{ tab=$script:tab }
  if ($r.code -ne 200) { Log "claim http=$($r.code) $($r.raw.Substring(0,[Math]::Min(200,$r.raw.Length)))" }
  return (Flatten (ParseJson $r))
}

# ---------- game model ----------
function LevelMult([int]$lvl) {
  # de(e) = (1 + .15*(min(e,10)-1)) * 1.05**max(0,e-10).
  # V8/Node compute integer `1.05**m` with its own pow(): neither the exact rational 105^m/100^m
  # nor .NET's Math.Pow matches it bit-for-bit (m=16/28 differ by 1 ulp). This table is
  # `1.05**m` captured from Node, so de() matches the server's reference numbers exactly.
  $m = [Math]::Max(0, $lvl - 10)
  $tail = 1.0
  if ($m -ge $PowTable.Count) { $tail = [Math]::Pow(1.05, $m) }
  else { $tail = $PowTable[$m] }
  return (1 + 0.15 * ([Math]::Min($lvl,10) - 1)) * $tail
}

function CreatureStats($c) {
  $role = $RoleMap[$c.species]; if (-not $role) { $role = 'attacker' }
  $rs = $RoleStats[$role]
  $rankIdx = [int]$c.rank
  if ($rankIdx -lt 0) { $rankIdx = 0 }
  if ($rankIdx -gt 8) { $rankIdx = 8 }
  $pot = @($c.pot)
  if ($c.pot -eq $null -or $pot.Count -lt 4) {
    $mids = @(15, 37, 52, 64, 75, 84, 91, 96, 99)   # he(rank) = round((lo+hi)/2) for F..SSS
    $d = $mids[$rankIdx]
    $pot = @($d,$d,$d,$d)
  }
  $rankPct = 100 + $RankPct[$rankIdx]
  $stage = [int]$c.stage
  $formMult = $StageMult[$stage - 1]
  if ($stage -eq 3) {
    $finIdx = [int]$c.final
    if ($finIdx -lt 0) { $finIdx = 0 }
    if ($finIdx -gt 2) { $finIdx = 2 }
    $formMult = $formMult * $FinalMult[$finIdx] / 100
  }
  $awk = 0
  if ($c.awaken) { $awk = [int]$c.awaken }
  $cMult = (LevelMult ([Math]::Max(1, [int]$c.level))) * $formMult * (100 + 1.5 * $awk) / 100 * ($rankPct / 100)
  $trait = $c.trait
  $isGiant = ($c.marks -ne $null) -and (@($c.marks) -contains 'giant')
  $hpPct = 100; if ($c.hpPct -ne $null) { $hpPct = [double]$c.hpPct }
  $atkPct = 100; if ($c.atkPct -ne $null) { $atkPct = [double]$c.atkPct }
  $hpMult = 1.0
  if ($trait -eq 'robust') { $hpMult = (100 + $Traits['robust']) / 100 }
  if ($isGiant) { $hpMult = $hpMult * 2 }
  $atkMult = 1.0
  if ($trait -eq 'claws') { $atkMult = (100 + $Traits['claws']) / 100 }
  $agileMult = 1.0
  if ($trait -eq 'agile') { $agileMult = (100 + $Traits['agile']) / 100 }
  $hp  = [Math]::Max(1, [Math]::Floor($rs.hp * $cMult * (0.8 + 0.4 * [double]$pot[0] / 100) * $hpMult * $hpPct / 100))
  $atk = [Math]::Max(1, [Math]::Floor($rs.atk * $cMult * (0.8 + 0.4 * [double]$pot[1] / 100) * $atkMult * $atkPct / 100))
  $def = [Math]::Round($rs.def * (0.8 + 0.4 * [double]$pot[2] / 100))
  $every = [Math]::Max(1, [Math]::Round($rs.every / (0.8 + 0.4 * [double]$pot[3] / 100) / $agileMult))
  return @{ role=$role; hp=$hp; atk=$atk; def=$def; every=$every; crit=$rs.crit }
}

function PowerOf([object[]]$stats, [switch]$Raw) {
  if (-not $stats -or $stats.Count -eq 0) { return 0 }
  $t = 0.0; $n = 0.0
  foreach ($s in $stats) {
    $w = 1.0; if ($s.role -eq 'support') { $w = 2.3 }
    $t += $w * $s.hp * (100 + $s.def) / 100
    $n += $w * ($s.atk * 1000 / $s.every) * (1 + $s.crit / 100)
  }
  if ($t -le 0 -or $n -le 0) { return 0 }
  if ($Raw) { return [Math]::Sqrt($t * $n) }
  return [Math]::Round([Math]::Sqrt($t * $n))
}

function SinglePower($c) { return (PowerOf @((CreatureStats $c))) }

function SquadIds($save) {
  $t = @()
  foreach ($id in @($save.squad)) {
    if ($t.Count -ge 3) { break }
    if ($save.creatures | Where-Object { $_.id -eq $id } | Select-Object -First 1) { $t += [int]$id }
  }
  if ($t.Count -eq 0 -and $save.creatures.Count -gt 0) { $t += [int]$save.creatures[0].id }
  return $t
}

function WoundOf($save, [int]$id) {
  if ($save.wounds -and ($save.wounds.PSObject.Properties.Name -contains "$id")) {
    return [Math]::Max(1, [int]$save.wounds."$id")
  }
  return 100
}

# Market price (coins) of a finished creature, 0 if it is not a sell candidate.
# Sell candidates: stage 3 (evolution finished), rank S or SS, final 0 (advanced form) or 1
# (legendary form). final 2 (supreme form) has no fixed price and is kept.
function SellPriceOf($c) {
  if ([int]$c.stage -lt 3) { return 0 }
  $rn = ''
  switch ([int]$c.rank) { 6 { $rn = 'S' } 7 { $rn = 'SS' } default { return 0 } }
  $fin = 0; if ($c.final -ne $null) { $fin = [int]$c.final }
  if ($fin -eq 0) { return [int]$SellPrice[$rn].advanced }
  if ($fin -eq 1) { return [int]$SellPrice[$rn].legendary }
  return 0
}

# Form name for display
function FormName($c) {
  $fin = 0; if ($c.final -ne $null) { $fin = [int]$c.final }
  if ($fin -eq 0) { return 'Advanced Form' }
  if ($fin -eq 1) { return 'Legendary Form' }
  return 'Supreme Form'
}

# 0 = SSS (rank 8), 1 = SS (7), 2 = S (6), 3 = lower
function RankTier($c) {
  $r = [int]$c.rank
  if ($r -ge 8) { return 0 }
  if ($r -eq 7) { return 1 }
  if ($r -eq 6) { return 2 }
  return 3
}

# Training priority: 1 SSS, 2 SS, 3 S, 4 other; not-yet-finished creatures first.
# Within a priority: more evolves to go first (stage 1 < 2 < 3), then lowest level, then highest power.
function TrainKey($c) {
  $rk = RankTier $c
  $fin = ($c.final -ne $null) -and ([int]$c.final -ge 1)
  $done = ([int]$c.stage -ge 3) -and $fin
  $bucket = 4
  if (-not $done) { $bucket = $rk + 1 } else { $bucket = 6 + $rk }
  return $bucket
}

# Sell candidates, cheapest first, formatted for the GUI list box.
# Returns @( @{ id; text; price } ... )
function SellCandidates($save) {
  $out = @()
  $mine = @{}
  $mm = $null
  try { $mm = MarketMine } catch { }
  if ($mm -and ($mm.PSObject.Properties.Name -contains 'mine')) {
    foreach ($m in @($mm.mine)) { if ($m -and ([string]$m.status -ne 'sold')) { $mine[[int]$m.id] = $true } }
  }
  foreach ($c in @($save.creatures)) {
    $price = SellPriceOf $c
    if ($price -le 0) { continue }
    if ($c.locked -eq $true) { continue }
    $rn = ''
    switch ([int]$c.rank) { 6 { $rn = 'S' } 7 { $rn = 'SS' } default { $rn = '?' } }
    $txt = ("#{0} | {1} | {2} | Lv{3} | {4:N0} coins" -f [int]$c.id, $rn, (FormName $c), [int]$c.level, $price)
    if ($mine.ContainsKey([int]$c.id)) { $txt += " | listed" }
    $out += [pscustomobject]@{ id=[int]$c.id; price=$price; text=$txt }
  }
  $out = @($out | Sort-Object price, id)
  return $out
}

function SquadPower($save) {
  $ids = SquadIds $save
  $stats = @()
  foreach ($id in $ids) {
    $c = $save.creatures | Where-Object { $_.id -eq $id } | Select-Object -First 1
    if (-not $c) { continue }
    $s = CreatureStats $c
    # Server power O(e) reads the unwounded h() stats; wounds only affect combat HP.
    $stats += $s
  }
  return (PowerOf $stats)
}
# E() of $n identical reference foxes (rank 3, default pot, no awaken) at level $t, stage $stage.
function RefCrew([int]$t, [int]$stage, [int]$n) {
  $stats = @()
  # reference fox carries the rank-3 midpoint potential: round((60+69)/2) = round(64.5) = 64 (.NET is half-to-even; JS is 65)
  $pot = @($RankMid[3], $RankMid[3], $RankMid[3], $RankMid[3])
  for ($i = 0; $i -lt $n; $i++) { $stats += (CreatureStats @{ species='fox'; rank=3; stage=$stage; level=$t; pot=$pot }) }
  # Node's E() returns Math.sqrt(t*n) unrounded; only the final need() applies Math.round.
  return (PowerOf $stats -Raw)
}

# k(e): reference power for area $area. Node: need(e) with e = area+1.
# Level t = C(e+1) (relative counter), crew count falls 2/3 as t crosses the evolve
# thresholds, and the reference squad evolves stage 2 -> 3 across t=20..36.
function AreaNeed([int]$area) {
  $e = $area + 1
  $t = 1 + [Math]::Floor(($e - 1) / 3) * 5 + (($e - 1) % 3) * 2
  $n = 1
  if ($t -ge $EvoLevel[0]) { $n = 2 }
  if ($t -ge $EvoLevel[1]) { $n = 3 }
  # Reference crew is always 3 identical foxes, or 2 while t <= 2 (independent of $n), 1-based.
  $copies = 3
  if ($t -le 2) { $copies = 2 }
  $r = @( $null, (RefCrew $t 1 $copies), (RefCrew $t 2 $copies), (RefCrew $t 3 $copies) )
  $j = 1.25
  if ($t -ge 20 -and $t -lt 36) {
    $x = ($t - 20) / 16
    $o = [Math]::Pow($r[2], 1 - $x) * [Math]::Pow($r[3], $x)
  } else {
    $a = 1.0
    if ($n -gt 1) { $a = [Math]::Min(1.0, ($t - $EvoLevel[$n - 2] + 2) / 8) }
    if ($a -ge 1) { $o = $r[$n] }
    else { $o = [Math]::Pow($r[$n - 1], 1 - $a) * [Math]::Pow($r[$n], $a) }
  }
  return [Math]::Round($o * $j)
}

function BossAvailable($save) {
  $a = [int]$save.area
  $sameArea = (((($a - 1) % 3) + 1) -eq 3)
  $i = [Math]::Floor(($a - 1) / 3)
  return ($sameArea -and $i -ge [int]$save.bossWon -and $i -lt 8)
}

# tt(e): may we press advance?
function CanAdvance($save, [double]$power) {
  if ($save.bossRoom) { return $false }
  if (BossAvailable $save) { return $false }
  if ([int]$save.area -ge 24) { return $false }
  if (-not $save.gate -and -not $save.auto) { return $false }
  $need = AreaNeed ([int]$save.area)
  if ($power -lt $need) { return $false }
  if ($save.gate) { return $true }
  if ($save.byMap) { return $false }
  $held = 0
  if ($save.heldAt) { $held = [double]$save.heldAt }
  if ($held -gt 0 -and $power -lt ($held * 1.1)) { return $false }
  return $true
}

function EvolveReady($c) {
  # Mirrors the client predicate Ve = e.stage<3 && e.level>=l[e.stage-1] (l = [10,30]),
  # which drives the "Ready to evolve" bar and the evolve-go button.
  if ([int]$c.stage -ge 3) { return $false }
  return ([int]$c.level -ge $EvoLevel[[int]$c.stage - 1])
}

function EvolveCost($save, $c) {
  $lab = 0
  if ($save.upgrades -and ($save.upgrades.PSObject.Properties.Name -contains 'lab')) { $lab = [int]$save.upgrades.lab }
  $base = $EvoCost[[int]$c.stage - 1]
  return [Math]::Round($base * (1 - 0.01 * $lab))
}

function UpgradeCost($save, [string]$k) {
  $cur = 0
  if ($save.upgrades -and ($save.upgrades.PSObject.Properties.Name -contains $k)) { $cur = [int]$save.upgrades.$k }
  if ($k -eq 'nest') { return 50 * ($cur + 1) }
  $dear = 1.0
  if ($cur -gt 30) { $dear = 1 + $UpgDear[$k] * ($cur - 30) / 10 }
  return ([Math]::Round($UpgBase[$k] * (2 + $cur) * $dear / 100)) * 50
}

# Server gate N(e,t): nest is capped by its own 50+50*(cur+1)>=300 rule (cur 5), every other
# upgrade is capped by its table cap AND by the tamer-level allowance wt = 3*min(lvl,10)+max(0,lvl-10).
# The bot's own pick order ($UpgPriority) is separate from this legality check.
function UpgradeAllowed($save, [string]$k) {
  $cur = 0
  if ($save.upgrades -and ($save.upgrades.PSObject.Properties.Name -contains $k)) { $cur = [int]$save.upgrades.$k }
  if ($k -eq 'nest') {
    # N(): nest needs 50 + i('nest',cur) < 300 where i = min(250, 10*cur) -> cur < 25
    return ($cur -lt $UpgCap['nest'])
  }
  if ($cur -ge $UpgCap[$k]) { return $false }
  return ($cur -lt (UpgradeCapTotal $save))
}

function TamerXpNeed([double[]]$n) {
  $s = 0.0
  for ($i = 0; $i -le $n.Length - 1; $i++) { $s += $n[$i] * ($n[$i] + 1) * (2 * $n[$i] + 1) }
  return $s
}
function TamerCum([int]$l) {
  if ($l -le 10) { return [Math]::Round(10 * ($l - 1) + 78 * [Math]::Pow(($l - 1) / 4, 5.7)) }
  $t = $l - 10; $n = $l - 1
  return [Math]::Round(10 * 9 + 78 * [Math]::Pow(9 / 4, 5.7)) + [Math]::Round(30 * ( (TamerXpNeed @($n)) - (TamerXpNeed @(9)) ) + 1000 * $t)
}
# wt(tamerXp): cap on total upgrade levels from tamer level; nest is separate.
# Derived tamer level (server gates rope tiers 1/2 and evolve stages on it). Cached because
# several decisions consult it in one cycle.
$script:tamerLevel = 0
function UpdateTamerLevel($save) {
  # TamerCum() returns a [long]; casting to [double] makes the comparison always true -> level 200.
  $xp = [int64][double]$save.tamerXp
  $lvl = 1
  while ($lvl -lt 200 -and $xp -ge (TamerCum ($lvl + 1))) { $lvl++ }
  $script:tamerLevel = $lvl
  return $lvl
}
function UpgradeCapTotal($save) {
  $xp = [double]$save.tamerXp
  $lvl = 1
  while ($lvl -lt 200 -and $xp -ge (TamerCum ($lvl + 1))) { $lvl++ }
  return (3 * [Math]::Min($lvl, 10) + [Math]::Max(0, $lvl - 10))
}

function UpgradeLevelsUsed($save) {
  $sum = 0
  foreach ($k in @('trade','workshop','training','camp','wagon','lab')) {
    if ($save.upgrades -and ($save.upgrades.PSObject.Properties.Name -contains $k)) { $sum += [int]$save.upgrades.$k }
  }
  return $sum
}

function Sync {
  # Heartbeat: keeps this tab marked as the live one so the server keeps hunting.
  # A 409 here is fatal in the real client (it stops the hunter), so surface it.
  $r = Post "/api/sync" @{ tab=$script:tab }
  $env = ParseJson $r
  $st = Flatten $env
  if ($r.code -eq 409 -or ($env -and $env.error -eq 'other_tab')) {
    Log "sync conflict http=$($r.code) other_tab (tab superseded by another session)"
    return $null
  }
  if ($st -and ($st.PSObject.Properties.Name -contains 'rev')) { return $st }
  return $null
}

function Take-Tab {
  # (Re)acquire the account's tab after a claim conflict, then make it the live one.
  # Claim alone is not enough: a sync/act is needed to bind the tab lease.
  $c = Post "/api/claim" @{ tab=$script:tab }
  if ($c.code -ne 200) { Log "re-claim http=$($c.code)"; return $null }
  $envC = ParseJson $c
  $stC = Flatten $envC
  $s = Post "/api/sync" @{ tab=$script:tab }
  $st = Flatten (ParseJson $s)
  if ($s.code -eq 200 -and $st) { return $st }
  Log ("re-claim sync http={0}" -f $s.code)
  if ($stC) { return $stC }
  return $null
}

function Act($action) {
  $r = Post "/api/act" @{ tab=$script:tab; action=$action }
  $env = ParseJson $r
  $st = Flatten $env
  $err = ""
  if ($env -and ($env.PSObject.Properties.Name -contains 'error')) { $err = $env.error }
  elseif ($r.raw -match '"error":"([^"]+)"') { $err = $Matches[1] }
  Log ("act {0} -> http={1} err={2} rev={3}" -f ($action | ConvertTo-Json -Depth 8 -Compress), $r.code, $err, $st.rev)
  return @{ code=$r.code; err=$err; state=$st }
}

# ---------- decisions ----------
function SortedCreatures($save) {
  $list = @()
  foreach ($c in $save.creatures) {
    $list += [pscustomobject]@{ id=[int]$c.id; p=(SinglePower $c); level=[int]$c.level; stage=[int]$c.stage; c=$c }
  }
  return @($list | Sort-Object -Property @{Expression='p';Descending=$true}, @{Expression='level';Descending=$true})
}

function WantedHunt($save) {
  $h = $save.hunt
  $want = @{ newSpecies=$true; ropeBy=@(0,0,0,0,0,1,10,10,10); ropeEth=10; releaseBelow=4; keepPerSpecies=0 }
  if (-not $h) { return $want }
  $same = ($h.newSpecies -eq $true) -and ([int]$h.ropeEth -eq 10) -and ([int]$h.releaseBelow -eq 4) -and ([int]$h.keepPerSpecies -eq 0)
  if ($same -and $h.ropeBy -and (($h.ropeBy -join ',') -eq '0,0,0,0,0,1,10,10,10')) { return $null }
  return $want
}

function DecideAndAct($save, $skipAdvance) {
  $errs = 0
  $rev = $save.rev
  $area = [int]$save.area
  $skipped = $false
  $backoff = $null
  $null = UpdateTamerLevel $save
  $power = SquadPower $save
  $need = AreaNeed ([int]$save.area)
  Log ("state rev={0} area={1} coins={2} tamerXp={3} squadP={4} need={5} ropes=[{6},{7},{8}] squad=[{9}] training=[{10}] auto={11} gate={12} bossRoom={13} tamerLevel={14}" -f `
    $save.rev, $save.area, $save.coins, [int]$save.tamerXp, $power, $need, $save.ropes, $save.ropes2, $save.ropes3, `
    ($save.squad -join ','), ($save.training -join ','), $save.auto, $save.gate, $save.bossRoom, $script:tamerLevel)

  # 0. memory drops and chests: pure free XP / loot, never awakens a creature.
  #    use_drops needs a target creature: give all drops of a kind to the strongest one
  #    (squad members are skipped by the bag UI; a squad creature still accepts it).
  $drops = @($save.drops)
  $sorted0 = SortedCreatures $save
  if ($drops.Count -gt 0 -and $sorted0.Count -gt 0) {
    $dropId = [int]$sorted0[0].id
    for ($k = 0; $k -lt $drops.Count; $k++) {
      $cnt = [int]$drops[$k]
      if ($cnt -le 0) { continue }
      $res = Act @{ type='use_drops'; id=$dropId; kind=[int]$k; count=1 }
      if ($res.state) { $save = $res.state; if ($res.err) { $errs++ } } else { $errs++ }
      if ($res.err -eq 'unknown_creature' -and $sorted0.Count -gt 1) { $sorted0 = @($sorted0 | Select-Object -Skip 1); continue }
      Sleep-Rnd 250 600
      $drops = @($save.drops)
    }
  }
  # chests: open every chest as soon as one is held (also runs at the top of each loop,
  # so a chest received mid-loop is opened on the very next cycle). 409 other_tab means
  # the tab lease lapsed: re-take the tab and retry instead of counting it as an error.
  $tries = 0
  while (@($save.chests).Count -gt 0 -and $tries -lt 4) {
    $tries++
    $res = Act @{ type='open_chests' }
    if ($res.state) { $save = $res.state }
    if ($res.code -eq 200 -and -not $res.err) { Sleep-Rnd 300 700; continue }
    if ($res.err -eq 'other_tab' -or $res.code -eq 409) {
      $stC = Take-Tab
      if ($stC) { $save = $stC }
      Sleep-Rnd 400 900
      continue
    }
    if (-not $res.state) { $errs++ }
    break
  }

  # 0b. back off from a doomed advance: the server answers 422 not_enough_power when our power
  #    (wounds included) sits below the real gate, so skip the send until we have margin again.
  $res = $null
  $backoff = @{ rev = $rev; area = $area; need = $need }
  if ($skipAdvance -and ($skipAdvance.area -eq [int]$save.area) -and ($power -lt ($skipAdvance.need * 1.03))) {
    $skipped = $true
    Log ("skip advance: P={0} need={1} (sent at rev {2}, {3} short)" -f $power, $need, $skipAdvance.rev, [Math]::Round($skipAdvance.need * 1.03 - $power))
  }

  # 1. hunt rules + auto advance
  $want = WantedHunt $save
  if ($want) {
    $res = Act @{ type='hunt_rules'; rules=$want }
    if ($res.state) { $save = $res.state; if ($res.err) { $errs++ } } else { $errs++ }
    Sleep-Rnd 400 900
  }
  if ($save.auto -ne $true) {
    $res = Act @{ type='auto_advance'; on=$true }
    if ($res.state) { $save = $res.state; if ($res.err) { $errs++ } } else { $errs++ }
    Sleep-Rnd 300 700
  }

  # 2. evolve anything that is actually ready (Ve); awakening is deliberately skipped
  #    (no 'awaken' action is ever sent, so no creature is forced awake).
  #    The server also caps how many creatures may sit above a given stage, so when
  #    that cap is reached an evolve answers 422 price_changed; skip those instead of
  #    firing one doomed request per creature.
  $sorted = SortedCreatures $save
  $noEvo = @{}
  $cappedStage = @{}
  for ($si = 0; $si -lt 2; $si++) {
    $above = @($save.creatures | Where-Object { [int]$_.stage -gt $si }).Count
    if ($above -ge 3) { $cappedStage[$si] = $true; Log ("evolve from stage {0} capped: {1} already above" -f $si, $above) }
  }
  foreach ($b in $sorted) {
    $c = $b.c
    if (-not (EvolveReady $c)) { continue }
    if ($cappedStage.ContainsKey([int]$c.stage - 1)) { continue }
    if ($noEvo.ContainsKey([int]$c.id)) { continue }
    $res = Act @{ type='evolve'; id=[int]$c.id }
    if ($res.state) { $save = $res.state }
    if ($res.err) {
      # the server is the authority on cost/eligibility: skip this creature for the rest of the cycle
      $noEvo[[int]$c.id] = $true
      if ($res.err -ne 'price_changed' -and $res.err -ne 'not_enough_ether' -and $res.err -ne 'max_level' -and $res.err -ne 'tamer_level') { $errs++ }
    } elseif (-not $res.state) { $errs++ }
    Sleep-Rnd 400 900
    $sorted = SortedCreatures $save
  }

  # 3. ropes: restock a tier only when it hits 0 (fiber 1000 / braided 500 / royal 5).
  #    Highest tier first, but never spend ether on them (coins only).
  $ropes = @([int]$save.ropes, [int]$save.ropes2, [int]$save.ropes3)
  $skipTier = @{}
  for ($tier = 2; $tier -ge 0; $tier--) {
    if ($ropes[$tier] -gt 0) { continue }
    if ($skipTier.ContainsKey($tier)) { continue }
    if ($RopeTamer[$tier] -gt $script:tamerLevel) { $skipTier[$tier] = $true; continue }
    $price = $RopePrice[$tier]
    $need = [int]$RopeTarget[$tier]
    if ($RopeLimit -gt 0) {
      $afford = [Math]::Floor([double]$save.coins / $price)
      if ($afford -le 0) { continue }
      $n = [Math]::Min($RopeLimit, [Math]::Min($need, [int]$afford))
    } else {
      $n = $need
    }
    $res = Act @{ type='buy_ropes'; count=$n; kind=$tier }
    if ($res.err -eq 'tamer_level') {
      # remember it so we do not retry this tier for the rest of the cycle
      $skipTier[$tier] = $true
      Log ("rope tier {0} needs a higher tamer level" -f $tier)
      continue
    }
    if ($res.state) { $save = $res.state; if ($res.err) { $errs++ } } else { $errs++ }
    Sleep-Rnd 400 900
  }

  # 4. upgrades: MANUAL ONLY. The bot never sends type='upgrade'; the owner buys
  #    upgrades by hand per account. (Helpers UpgradeCost/UpgradeAllowed are kept
  #    for reference/logging only.)
  if ($false) {
    $bestUpg = $null
  $cands = @()
  foreach ($k in @('trade','workshop','training','camp','wagon','lab','nest')) {
    if (-not (UpgradeAllowed $save $k)) { continue }
    $cost = UpgradeCost $save $k
    if ([double]$save.coins -ge $cost) { $cands += @{ k=$k; cost=$cost } }
  }
  if ($cands.Count -gt 0) {    $trade = @($cands | Where-Object { $_.k -eq 'trade' })
    if ($trade.Count -gt 0) { $bestUpg = 'trade'; $bestCost = $trade[0].cost }
    else {
      foreach ($cd in $cands) {
        if ($cd.cost -lt $bestCost) { $bestCost = [double]$cd.cost; $bestUpg = $cd.k }
      }
    }
  }
  if ($bestUpg) {
    $res = Act @{ type='upgrade'; id=$bestUpg }
    if ($res.state) { $save = $res.state; if ($res.err) { $errs++ } } else { $errs++ }
    Sleep-Rnd 500 1200
  }
  }

  # 5. squad is locked: never send type='squad'.
  $sorted = SortedCreatures $save
  $cur = SquadIds $save

  # 6. training slots: SSS goes in first (it replaces the current trainee), then whatever
  #    is closest to finishing. Caps: SSS trains to 50, everything else to 44 (evolves at
  #    30). Finished creatures (stage 3, final >= 1) are left alone unless SSS.
  #    Squad members are never trained.
  $roleOf = @{}
  foreach ($id in $cur) { $roleOf[[int]$id] = 'squad' }

  $cands = @()
  foreach ($c in @($save.creatures)) {
    if ($roleOf.ContainsKey([int]$c.id)) { continue }
    $isSSS = ([int]$c.rank -ge 8)
    $cap = $(if ($isSSS) { $TrainCapSSS } else { $TrainCapOther })
    $lvl = [int]$c.level
    if ($lvl -ge $cap) { continue }
    $fin = ((($c.final -ne $null) -and ([int]$c.final -ge 1)) -and ([int]$c.stage -ge 3))
    if ($fin -and -not $isSSS) { continue }
    $stg = [int]$c.stage
    $cands += [pscustomobject]@{
      id=[int]$c.id; key=(TrainKey $c); done=$fin; tier=(RankTier $c)
      stage=$stg; level=$lvl; power=(SinglePower $c)
    }
  }
  $cands = @($cands | Sort-Object `
    @{Expression={ if ($_.done) { 1 } else { 0 } }}, `
    @{Expression='key'}, `
    @{Expression={ $_.stage }}, `
    @{Expression='level'}, `
    @{Expression='power';Descending=$true})
  $trainWant = @($cands | Select-Object -First 2 | ForEach-Object { $_.id })
  $curTrain = @($save.training | ForEach-Object { [int]$_ })
  if (($curTrain -join ',') -ne ($trainWant -join ',')) {
    $res = Act @{ type='train'; ids=$trainWant }
    if ($res.state) { $save = $res.state; if ($res.err) { $errs++ } } else { $errs++ }
    Sleep-Rnd 400 900
    $cur = SquadIds $save
  }
  Log ("train slots=[{0}] candidates=[{1}]" -f ($trainWant -join ','), (($cands | Select-Object -First 6 | ForEach-Object { "$($_.id):T$($_.tier):S$($_.stage):L$($_.level)" }) -join ' '))
  # 6b. release-all below S grade, only while the GUI's "Release under-S" switch is on
  #     (release_<tag>.txt exists and is not "0"). Never touches squad, training holders
  #     or locked creatures.
  if ($Tag) {
    $rf = Join-Path $PSScriptRoot "release_$Tag.txt"
    $relOn = ((Test-Path -LiteralPath $rf) -and ((Get-Content -LiteralPath $rf -Raw -ErrorAction SilentlyContinue) -notmatch '^\s*0\s*$'))
    if ($relOn) {
      $rel = @()
      foreach ($c in @($save.creatures)) {
        if ($cur -contains [int]$c.id) { continue }
        if ($trainWant -contains [int]$c.id) { continue }
        if ($c.locked -eq $true) { continue }
        # S (6) and up is kept; SSS (8) therefore never released, only sold on purpose
        if ([int]$c.rank -ge 6) { continue }
        $rel += [int]$c.id
      }
      if ($rel.Count -gt 0) {
        # one release action per request (the client sends {type:'release', id})
        foreach ($rid in $rel) {
          $res = Act @{ type='release'; id=$rid }
          if ($res.state) { $save = $res.state; if ($res.err) { $errs++ } } else { $errs++ }
          Sleep-Rnd 250 600
        }
        Log ("released under-S ids=[{0}]" -f ($rel -join ','))
      }
    }
  }
  $cur = SquadIds $save
  $sorted = SortedCreatures $save

  # 6c. sell candidates: finished S/SS Advanced or Legendary form at a fixed price.
  #     Only the account's "sell" tick list decides; locked/squad/training creatures
  #     are sold by hand once they are in the list (the market allows those too).
  $sellIds = @()
  if ($Tag) {
    $sf = Join-Path $PSScriptRoot "sell_$Tag.txt"
    if (Test-Path -LiteralPath $sf) {
      foreach ($ln in (Get-Content -LiteralPath $sf -ErrorAction SilentlyContinue)) {
        $t = ("$ln").Trim()
        if ($t -match '^\d+$') { $sellIds += [int]$t }
      }
    }
  }
  if ($sellIds.Count -gt 0) {
    $mine = $null
    foreach ($sid in $sellIds) {
      $c = $save.creatures | Where-Object { $_.id -eq $sid } | Select-Object -First 1
      if (-not $c) { continue }
      $price = SellPriceOf $c
      if ($price -le 0) { continue }
      if ($c.locked -eq $true) { continue }
      # already listed? (own listing with this creature id, not yet finished)
      if (-not $mine) { $mine = MarketMine }
      $listed = $false
      if ($mine -and ($mine.PSObject.Properties.Name -contains 'mine')) {
        foreach ($m in @($mine.mine)) {
          if ($m -and ([int]$m.id -eq $sid) -and ([string]$m.status -ne 'sold')) { $listed = $true; break }
        }
      }
      if ($listed) { continue }
      $err = MarketList $sid 'crystals' $price
      if ($err) {
        $errs++
        if ("$err" -match 'too_many_listings') { Log "sell: listing slots full, stop listing this cycle"; break }
      }
      Sleep-Rnd 400 900
    }
  }

  # 7. advance / boss when the client gate passes
  $null = UpdateTamerLevel $save
  $power = SquadPower $save
  $need = AreaNeed ([int]$save.area)
  if (CanAdvance $save $power) {
    $res = $null
    if (-not $skipped) { $res = Act @{ type='advance' } }
    if ($res -and $res.state) { $save = $res.state; if ($res.err) { $errs++ } }
    if ($res -and $res.err -eq 'not_enough_power') {
      $backoff = @{ rev = $rev; area = $area; need = $need }
      Log ("advance refused: not_enough_power P={0} need={1}; backing off until P>={2}" -f $power, $need, [Math]::Round($need * 1.03))
    } elseif (-not $skipped) {
      $backoff = $null
    }
    Sleep-Rnd 800 1600
  } elseif ($save.bossRoom) {
    if ($power -ge $need) {
      $res = Act @{ type='boss' }
      if ($res.state) { $save = $res.state; if ($res.err) { $errs++ } }
      Sleep-Rnd 800 1600
    } else {
      Log ("hold boss: P={0} need={1}" -f $power, $need)
    }
  } else {
    Log ("hold advance: P={0} need={1} auto={2} byMap={3} heldAt={4}" -f $power, $need, $save.auto, $save.byMap, $save.heldAt)
  }

  # 8. daily missions and pass rewards
  if ($save.daily -and $save.daily.list) {
    $list = @($save.daily.list)
    # claim all completed missions first so the swap/light checks see fresh state
    for ($i = 0; $i -lt $list.Count; $i++) {
      $item = $list[$i]
      if ($item -and ($item.got -ne $true) -and ([Math]::Floor($item.have) -ge [Math]::Floor($item.need))) {
        $res = Act @{ type='daily_claim'; i=$i }
        if ($res.state) { $save = $res.state; if ($res.err) { $errs++ } }
        Sleep-Rnd 200 500
      }
    }
    # one free swap a day: replace a mission we cannot complete
    if ($save.daily -and $save.daily.swap -eq $false) {
      $list = @($save.daily.list)
      $i = 0; $un = -1
      foreach ($item in $list) {
        if ($item -and ($item.got -ne $true) -and ([Math]::Floor($item.have) -lt [Math]::Floor($item.need))) { $un = $i; break }
        $i++
      }
      if ($un -ge 0) {
        $res = Act @{ type='daily_swap'; i=$un }
        if ($res.state) { $save = $res.state; if ($res.err) { $errs++ } }
        Sleep-Rnd 200 500
      }
    }
    # light the daily shield once at least two missions are done
    if ($save.daily -and $save.daily.lit -ne $true) {
      $lit = 0
      foreach ($item in @($save.daily.list)) {
        if ($item -and (($item.got -eq $true) -or ([Math]::Floor($item.have) -ge [Math]::Floor($item.need)))) { $lit++ }
      }
      if ($lit -ge 2) {
        $res = Act @{ type='daily_light' }
        if ($res.state) { $save = $res.state; if ($res.err) { $errs++ } }
        Sleep-Rnd 200 500
      }
    }
  }
  if ($save.pass -and $save.pass.id) {
    $pass = $save.pass
    $tier = [Math]::Min(40, [Math]::Floor([double]$pass.pts / 400))
    $gotF = @{}
    foreach ($x in @($pass.f)) { $gotF[[int]$x] = $true }
    $gotP = @{}
    foreach ($x in @($pass.p)) { $gotP[[int]$x] = $true }
    $sides = @('f')
    if ($pass.prem) { $sides += 'p' }
    foreach ($side in $sides) {
      $sideIdx = if ($side -eq 'f') { 0 } else { 1 }
      for ($i = 0; $i -lt $tier; $i++) {
        # creature rewards need a species choice, the client leaves them to the slot button
        if ($PassKind[$i][$sideIdx] -eq 'creature') { continue }
        if ($side -eq 'f' -and $gotF.ContainsKey($i)) { continue }
        if ($side -eq 'p' -and $gotP.ContainsKey($i)) { continue }
        $r = Post "/api/pass/claim" @{ tab=$script:tab; i=$i; side=$side }
        $envp = ParseJson $r
        $stp = Flatten $envp
        $ep = ""
        if ($envp -and ($envp.PSObject.Properties.Name -contains 'error')) { $ep = $envp.error }
        elseif ($r.raw -match '"error":"([^"]+)"') { $ep = $Matches[1] }
        Log ("passClaim i={0} side={1} -> http={2} err={3}" -f $i, $side, $r.code, $ep)
        if ($stp) { $save = $stp }
        if ($ep) { $errs++ } elseif (-not $stp) { $errs++ }
        Sleep-Rnd 200 500
      }
    }
  }

  return @{ errs=$errs; state=$save; power=$power; need=$need; backoff=$backoff }
}

# ---------- main loop ----------
$skipAdvance = $null
Log "bot start tab=$($script:tab) loop=$Loop wait=$HoldSeconds"

$n = 0
$conflicts = 0
while ($true) {
  if ((Test-Path -LiteralPath "$PSScriptRoot\stop_$Tag.txt") -or (Test-Path -LiteralPath $StopFile)) { Log "stop file found"; break }
  if ($n -gt 0) {
    if ($KeepAlive) { Start-Sleep -Seconds ([int](Rnd ($KeepAliveSeconds - 15) ($KeepAliveSeconds + 15))) }
    else { Start-Sleep -Seconds $HoldSeconds }
  }
  # Claim -> short settle -> sync. The claim at the top of the loop IS the sync's claim, so the
  # tab is owned right before we act; an extra claim here would just burn the lease again.
  $c = Post "/api/claim" @{ tab=$script:tab }
  $cEnv = ParseJson $c
  $st = Flatten $cEnv
  if ($c.code -ne 200 -or -not $st) { Log "claim failed http=$($c.code)"; Start-Sleep -Seconds 3; continue }
  # raw stats (ether/sss/ethereals) are dropped by Flatten; keep the claim's copy for the GUI snapshot
  $script:Stats = $null
  if ($cEnv -and ($cEnv.PSObject.Properties.Name -contains 'save') -and $cEnv.save -and ($cEnv.save.PSObject.Properties.Name -contains 'stats')) { $script:Stats = $cEnv.save.stats }
  Start-Sleep -Milliseconds ([int](Rnd 300 700))
  $hb = Sync
  if (-not $hb) {
    # Another session (e.g. the game open in a browser) holds this account's tab.
    # Re-claim and rebind; if it keeps failing, stop cleanly instead of spinning on 409s.
    $conflicts++
    $st2 = Take-Tab
    if ($st2) { $st = $st2; $conflicts = 0 }
    if ($conflicts -ge 3) { Log "tab conflict persists after 3 tries; bot stopping"; break }
    if (-not $st2) { continue }
  } else { $st = $hb }
  $beforeRev = [int]$st.rev
  if ($KeepAlive) {
    # Session-only: the claim + sync above is the whole cycle; no actions are played.
    $r = @{ errs=0; state=$st; power=(SquadPower $st); need=(AreaNeed ([int]$st.area)); backoff=$null }
  } else {
    $r = DecideAndAct $st $skipAdvance
    $skipAdvance = $r.backoff
  }
  $st = $r.state
  $moved = ([int]$st.rev -ne $beforeRev)
  $n++
  Log ("loop {0} done errs={1} rev={2} P={3} need={4} area={5}" -f ($n-1), $r.errs, $st.rev, $r.power, $r.need, $st.area)
  # last save snapshot for the GUI's coin-transfer precheck (logs\<tag>.lastsave.json)
  try {
    $squadRaw = @($st.squad | ForEach-Object { [int]$_ })
    $sqPower = [double]$r.power
    $cl = @()
    foreach ($c in @($st.creatures)) {
      $cl += [ordered]@{
        id = [int]$c.id; locked = [bool]$c.locked
        in_squad = [bool]($squadRaw -contains [int]$c.id)
        rank = [int]$c.rank; stage = [int]$c.stage; final = [int]$c.final
        level = [int]$c.level; awaken = [int]$c.awaken
        name = [string]$c.name; species = [string]$c.species
        element = [string]$c.element; trait = [string]$c.trait
      }
    }
    $ss = $script:Stats
    $snap = [ordered]@{
      at = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); rev = [int64]$st.rev
      coins = [int64]$st.coins; area = [int]$st.area; power = $sqPower
      ether = $(if ($ss) { [int64]$ss.ether } else { 0 })
      sss = $(if ($ss) { [int]$ss.sss } else { 0 })
      ethereals = $(if ($ss) { [int]$ss.ethereals } else { 0 })
      ropes = [int]$st.ropes; ropes2 = [int]$st.ropes2; ropes3 = [int]$st.ropes3
      last_creature = [int]$st.last_creature
      squad = $squadRaw; training = @($st.training | ForEach-Object { [int]$_ })
      creatures = $cl
    }
    $lsPath = Join-Path $PSScriptRoot ("logs\{0}.lastsave.json" -f $Tag)
    $lsTmp = "$lsPath.tmp"
    Set-Content -LiteralPath $lsTmp -Value ($snap | ConvertTo-Json -Depth 5 -Compress) -Encoding ascii -NoNewline
    Move-Item -LiteralPath $lsTmp -Destination $lsPath -Force
  } catch { Log ("lastsave write failed: {0}" -f $_.Exception.Message) }
  if ($Loop -gt 0 -and $n -ge $Loop) { break }
  if (-not $moved -and -not $KeepAlive) { Start-Sleep -Seconds ([int](Rnd 10 25)) }
}
Log "bot end"
