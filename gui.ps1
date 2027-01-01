# Arcadia bot control panel.
#   powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File .\gui.ps1
# Lists accounts, starts/stops one hidden bot.ps1 process per account, tails its log.
# All backend work goes through accountlib.ps1 (Start-Account / Stop-Account / Get-BotProcessMap).
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\botlib.ps1"
. "$PSScriptRoot\accountlib.ps1"

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
[System.Windows.Forms.Application]::EnableVisualStyles()

# single instance: a second launch shows a note and exits
$script:GuiCreated = $false
$script:GuiMutex = New-Object System.Threading.Mutex($true, "Local\ArcadiaBotKitGui", [ref]$script:GuiCreated)
if (-not $script:GuiCreated) {
  [void][System.Windows.Forms.MessageBox]::Show("Arcadia Bot GUI is already running.", "Arcadia Bot")
  exit
}

# palette (design tokens from Desktop\GUI Arcadia)
$C_Bg = [System.Drawing.Color]::FromArgb(247, 249, 252)
$C_Ink = [System.Drawing.Color]::FromArgb(51, 51, 51)
$C_InkSec = [System.Drawing.Color]::FromArgb(122, 134, 154)
$C_Border = [System.Drawing.Color]::FromArgb(230, 235, 245)
$C_Cobalt = [System.Drawing.Color]::FromArgb(53, 80, 220)
$C_Blue = [System.Drawing.Color]::FromArgb(33, 115, 209)
$C_Emerald = [System.Drawing.Color]::FromArgb(16, 185, 129)
$C_EmeraldBg = [System.Drawing.Color]::FromArgb(236, 253, 245)
$C_Danger = [System.Drawing.Color]::FromArgb(225, 29, 72)
$C_RoseBg = [System.Drawing.Color]::FromArgb(255, 241, 242)

$form = New-Object System.Windows.Forms.Form
$form.Text = "Arcadia Bot"
$form.Size = New-Object System.Drawing.Size -ArgumentList @(1320, 790)
$form.MinimumSize = New-Object System.Drawing.Size -ArgumentList @(1200, 700)
$form.StartPosition = "CenterScreen"
$form.BackColor = $C_Bg
$form.ForeColor = $C_Ink
$form.Font = New-Object System.Drawing.Font -ArgumentList @("Segoe UI", 9)
$icoPath = Join-Path $script:Root "arcadia.ico"
if (Test-Path -LiteralPath $icoPath) { try { $form.Icon = New-Object System.Drawing.Icon($icoPath) } catch { } }

$lblTotals = New-Object System.Windows.Forms.Label
$lblTotals.Text = "Total SSS: 0    Total Coins: 0    Total Ether: 0    Coins/h: -"
$lblTotals.Location = New-Object System.Drawing.Point -ArgumentList @(12, 10)
$lblTotals.Size = New-Object System.Drawing.Size -ArgumentList @(1280, 24)
$lblTotals.Anchor = 'Top,Left,Right'
$lblTotals.BackColor = $C_Cobalt
$lblTotals.ForeColor = [System.Drawing.Color]::White
$lblTotals.TextAlign = 'MiddleLeft'
$lblTotals.Padding = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
$lblTotals.Font = New-Object System.Drawing.Font -ArgumentList @("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($lblTotals)

# ---------- accounts grid ----------
$grid = New-Object System.Windows.Forms.DataGridView
$grid.Location = New-Object System.Drawing.Point -ArgumentList @(12, 44)
$grid.Size = New-Object System.Drawing.Size -ArgumentList @(1280, 264)
$grid.Anchor = 'Top,Left,Right'
$grid.AllowUserToAddRows = $false
$grid.AllowUserToDeleteRows = $false
$grid.AllowUserToResizeRows = $false
$grid.RowHeadersVisible = $false
$grid.SelectionMode = 'FullRowSelect'
$grid.MultiSelect = $false
$grid.AutoSizeColumnsMode = 'Fill'
$grid.BackgroundColor = [System.Drawing.Color]::White
$grid.BorderStyle = 'FixedSingle'
$grid.GridColor = $C_Border
$grid.EnableHeadersVisualStyles = $false
$grid.ColumnHeadersDefaultCellStyle.BackColor = $C_EmeraldBg
$grid.ColumnHeadersDefaultCellStyle.ForeColor = $C_Cobalt
$grid.ColumnHeadersDefaultCellStyle.SelectionBackColor = $C_EmeraldBg
$grid.ColumnHeadersDefaultCellStyle.SelectionForeColor = $C_Cobalt
$grid.ColumnHeadersBorderStyle = 'Single'
$grid.DefaultCellStyle.SelectionBackColor = $C_EmeraldBg
$grid.DefaultCellStyle.SelectionForeColor = $C_Ink
$grid.AlternatingRowsDefaultCellStyle.BackColor = $C_Bg
$colEmail = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colEmail.Name = 'email'; $colEmail.HeaderText = 'Email'; $colEmail.ReadOnly = $true; $colEmail.FillWeight = 200
$colStatus = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colStatus.Name = 'status'; $colStatus.HeaderText = 'Status'; $colStatus.ReadOnly = $true; $colStatus.FillWeight = 70
$colPid = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colPid.Name = 'pid'; $colPid.HeaderText = 'PID'; $colPid.ReadOnly = $true; $colPid.FillWeight = 55
$colEnabled = New-Object System.Windows.Forms.DataGridViewCheckBoxColumn
$colEnabled.Name = 'enabled'; $colEnabled.HeaderText = 'Enabled'; $colEnabled.FillWeight = 60
$colSss = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colSss.Name = 'sss'; $colSss.HeaderText = 'SSS'; $colSss.ReadOnly = $true; $colSss.FillWeight = 45
$colCoins = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colCoins.Name = 'coins'; $colCoins.HeaderText = 'Coins'; $colCoins.ReadOnly = $true; $colCoins.FillWeight = 100
$colEther = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colEther.Name = 'ether'; $colEther.HeaderText = 'Ether'; $colEther.ReadOnly = $true; $colEther.FillWeight = 100
$colRopes = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colRopes.Name = 'ropes'; $colRopes.HeaderText = 'Ropes'; $colRopes.ReadOnly = $true; $colRopes.FillWeight = 90
$colCph = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
$colCph.Name = 'coinsh'; $colCph.HeaderText = 'Coins/h'; $colCph.ReadOnly = $true; $colCph.FillWeight = 85
$grid.Columns.AddRange([System.Windows.Forms.DataGridViewColumn[]]@($colEmail, $colStatus, $colPid, $colEnabled, $colSss, $colCoins, $colEther, $colRopes, $colCph))
$form.Controls.Add($grid)

# ---------- buttons ----------
$y = 322
function New-Btn([string]$text, [int]$x, [int]$w) {
  $b = New-Object System.Windows.Forms.Button
  $b.Text = $text
  $b.Location = New-Object System.Drawing.Point -ArgumentList @($x, $y)
  $b.Size = New-Object System.Drawing.Size -ArgumentList @($w, 30)
  $b.Anchor = 'Top,Left'
  $form.Controls.Add($b)
  return $b
}
$btnStart   = New-Btn "Start selected" 12 130
$btnStop    = New-Btn "Stop selected" 150 130
$btnStartAll= New-Btn "Start all enabled" 288 140
$btnStopAll = New-Btn "Stop all" 436 110
$btnRefresh = New-Btn "Refresh" 554 90
$btnRelLow  = New-Btn "Release under-S" 644 120

# ---------- add account ----------
$y = 362
$lblEm = New-Object System.Windows.Forms.Label
$lblEm.Text = "New account:"; $lblEm.Location = New-Object System.Drawing.Point -ArgumentList @(12, ($y + 5)); $lblEm.AutoSize = $true
$txtEm = New-Object System.Windows.Forms.TextBox
$txtEm.Location = New-Object System.Drawing.Point -ArgumentList @(100, $y); $txtEm.Size = New-Object System.Drawing.Size -ArgumentList @(230, 24)
$lblPw = New-Object System.Windows.Forms.Label
$lblPw.Text = "Password:"; $lblPw.Location = New-Object System.Drawing.Point -ArgumentList @(345, ($y + 5)); $lblPw.AutoSize = $true
$txtPw = New-Object System.Windows.Forms.TextBox
$txtPw.Location = New-Object System.Drawing.Point -ArgumentList @(415, $y); $txtPw.Size = New-Object System.Drawing.Size -ArgumentList @(180, 24)
$btnAdd = New-Object System.Windows.Forms.Button
$btnAdd.Text = "Add account"; $btnAdd.Location = New-Object System.Drawing.Point -ArgumentList @(610, ($y - 2)); $btnAdd.Size = New-Object System.Drawing.Size -ArgumentList @(110, 28)
$btnRemove = New-Object System.Windows.Forms.Button
$btnRemove.Text = "Remove selected"; $btnRemove.Location = New-Object System.Drawing.Point -ArgumentList @(730, ($y - 2)); $btnRemove.Size = New-Object System.Drawing.Size -ArgumentList @(130, 28)
$form.Controls.AddRange(@($lblEm,$txtEm,$lblPw,$txtPw,$btnAdd,$btnRemove))

# ---------- selected account: edit credentials + proxy ----------
$y = 394
function New-Lbl([string]$text, [int]$x) {
  $l = New-Object System.Windows.Forms.Label
  $l.Text = $text; $l.Location = New-Object System.Drawing.Point -ArgumentList @($x, ($y + 5)); $l.AutoSize = $true
  $form.Controls.Add($l); return $l
}
$script:Ph = @{}
$script:XferBusy = $false
function New-Txt([int]$x, [int]$w, [string]$ph) {
  $t = New-Object System.Windows.Forms.TextBox
  $t.Location = New-Object System.Drawing.Point -ArgumentList @($x, $y)
  $t.Size = New-Object System.Drawing.Size -ArgumentList @($w, 24)
  $t.Anchor = 'Top,Left'
  $t.Tag = $ph
  $script:Ph[$t] = $ph
  $form.Controls.Add($t); return $t
}
# grey hint text that is not part of the value
function Ph-Show($t) {
  $ph = [string]$t.Tag
  if ($ph -and $t.Text -eq "" -and -not $t.Focused) { $t.ForeColor = [System.Drawing.Color]::Gray; $t.Text = $ph }
}
function Ph-Value($t) {
  $ph = [string]$t.Tag
  if ($ph -and $t.Text -eq $ph) { return "" }
  return $t.Text
}
function Ph-Set($t, [string]$v) { $t.Text = ""; Ph-Show $t; if ($v) { $t.ForeColor = [System.Drawing.Color]::Black; $t.Text = $v } }
$lblSelEm = New-Lbl "Selected:" 12
$txtEdEm = New-Txt 78 210 "email"
$lblEdPw = New-Lbl "Password:" 296
$txtEdPw = New-Txt 360 150 "password"
$lblEdPx = New-Lbl "Proxy:" 518
$txtEdPx = New-Txt 562 220 "http://user:pass@host:port (blank = direct)"
$btnEdPxTest = New-Object System.Windows.Forms.Button
$btnEdPxTest.Text = "Test"; $btnEdPxTest.Location = New-Object System.Drawing.Point -ArgumentList @(788, ($y - 2)); $btnEdPxTest.Size = New-Object System.Drawing.Size -ArgumentList @(60, 28)
$btnEdSave = New-Object System.Windows.Forms.Button
$btnEdSave.Text = "Save"; $btnEdSave.Location = New-Object System.Drawing.Point -ArgumentList @(854, ($y - 2)); $btnEdSave.Size = New-Object System.Drawing.Size -ArgumentList @(80, 28)
$btnEdSave.Anchor = 'Top,Right'
$form.Controls.AddRange(@($btnEdPxTest,$btnEdSave))

# ---------- coin transfer from the selected account ----------
$y = 430
$lblXfer = New-Lbl "Ether to:" 12
$cmbXfer = New-Object System.Windows.Forms.ComboBox
$cmbXfer.Location = New-Object System.Drawing.Point -ArgumentList @(78, $y); $cmbXfer.Size = New-Object System.Drawing.Size -ArgumentList @(210, 24)
$cmbXfer.DropDownStyle = 'DropDownList'
$lblXferAmt = New-Lbl "Amount:" 296
$txtXferAmt = New-Txt 356 110 "ether"
$btnXfer = New-Object System.Windows.Forms.Button
$btnXfer.Text = "Transfer"; $btnXfer.Location = New-Object System.Drawing.Point -ArgumentList @(474, ($y - 2)); $btnXfer.Size = New-Object System.Drawing.Size -ArgumentList @(90, 28)
$form.Controls.AddRange(@($cmbXfer,$btnXfer))

# ---------- sell list (ids the bot may list at the fixed price) ----------
$y = 466
$lblSell = New-Lbl "Sell ids:" 12
$txtSell = New-Txt 78 240 "e.g. 123,456 (blank = sell nothing)"
$btnSellLoad = New-Object System.Windows.Forms.Button
$btnSellLoad.Text = "Reload/save list"; $btnSellLoad.Location = New-Object System.Drawing.Point -ArgumentList @(326, ($y - 2)); $btnSellLoad.Size = New-Object System.Drawing.Size -ArgumentList @(110, 28)
$btnSellPick = New-Object System.Windows.Forms.Button
$btnSellPick.Text = "Pick to sell..."; $btnSellPick.Location = New-Object System.Drawing.Point -ArgumentList @(442, ($y - 2)); $btnSellPick.Size = New-Object System.Drawing.Size -ArgumentList @(100, 28)
$form.Controls.AddRange(@($btnSellLoad,$btnSellPick))

foreach ($t in @($txtEdEm,$txtEdPw,$txtEdPx,$txtXferAmt,$txtSell)) {
  $t.add_GotFocus({ param($s,$e) if ($s.Text -eq [string]$s.Tag) { $s.Text = ""; $s.ForeColor = [System.Drawing.Color]::Black } })
  $t.add_LostFocus({ param($s,$e) Ph-Show $s })
  Ph-Show $t
}

# ---------- message line ----------
$lblMsg = New-Object System.Windows.Forms.Label
$lblMsg.Location = New-Object System.Drawing.Point -ArgumentList @(12, 502)
$lblMsg.Size = New-Object System.Drawing.Size -ArgumentList @(1280, 20)
$lblMsg.Anchor = 'Top,Left,Right'
$lblMsg.ForeColor = [System.Drawing.Color]::DimGray
$form.Controls.Add($lblMsg)

# ---------- log tail ----------
$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Location = New-Object System.Drawing.Point -ArgumentList @(12, 528)
$txtLog.Size = New-Object System.Drawing.Size -ArgumentList @(1020, 200)
$txtLog.Anchor = 'Top,Bottom,Left,Right'
$txtLog.MultiLine = $true
$txtLog.ReadOnly = $true
$txtLog.ScrollBars = 'Vertical'
$txtLog.Font = New-Object System.Drawing.Font -ArgumentList @("Consolas", 9)
$txtLog.WordWrap = $false
$txtLog.BackColor = [System.Drawing.Color]::White
$txtLog.ForeColor = $C_Ink
$form.Controls.Add($txtLog)

# ---------- SSS panel (right of the log) ----------
$pnlSss = New-Object System.Windows.Forms.Panel
$pnlSss.Location = New-Object System.Drawing.Point -ArgumentList @(1044, 528)
$pnlSss.Size = New-Object System.Drawing.Size -ArgumentList @(248, 200)
$pnlSss.Anchor = 'Top,Bottom,Right'
$pnlSss.BackColor = [System.Drawing.Color]::White
$pnlSss.BorderStyle = 'FixedSingle'
$form.Controls.Add($pnlSss)

$lblSssHead = New-Object System.Windows.Forms.Label
$lblSssHead.Text = "BEST CREATURE"
$lblSssHead.Location = New-Object System.Drawing.Point -ArgumentList @(8, 6)
$lblSssHead.Size = New-Object System.Drawing.Size -ArgumentList @(232, 18)
$lblSssHead.Font = New-Object System.Drawing.Font -ArgumentList @("Segoe UI", 8, [System.Drawing.FontStyle]::Bold)
$lblSssHead.ForeColor = $C_Cobalt
$pnlSss.Controls.Add($lblSssHead)

$picSss = New-Object System.Windows.Forms.PictureBox
$picSss.Location = New-Object System.Drawing.Point -ArgumentList @(8, 28)
$picSss.Size = New-Object System.Drawing.Size -ArgumentList @(96, 96)
$picSss.SizeMode = 'Zoom'
$picSss.BackColor = $C_Bg
$pnlSss.Controls.Add($picSss)

$lblSssName = New-Object System.Windows.Forms.Label
$lblSssName.Location = New-Object System.Drawing.Point -ArgumentList @(112, 28)
$lblSssName.Size = New-Object System.Drawing.Size -ArgumentList @(128, 96)
$lblSssName.Font = New-Object System.Drawing.Font -ArgumentList @("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$lblSssName.ForeColor = $C_Ink
$pnlSss.Controls.Add($lblSssName)

$lblSssTrait = New-Object System.Windows.Forms.Label
$lblSssTrait.Location = New-Object System.Drawing.Point -ArgumentList @(8, 130)
$lblSssTrait.Size = New-Object System.Drawing.Size -ArgumentList @(232, 62)
$lblSssTrait.Font = New-Object System.Drawing.Font -ArgumentList @("Segoe UI", 9)
$lblSssTrait.ForeColor = $C_InkSec
$pnlSss.Controls.Add($lblSssTrait)

# ---------- state ----------
$script:Rows = @()   # array of pscustomobject {email;tag;rowIndex}

function Set-Msg([string]$m) { $lblMsg.Text = $m }

function Get-TagOfRow([int]$i) {
  if ($i -lt 0 -or $i -ge $script:Rows.Count) { return $null }
  return $script:Rows[$i]
}

function Refresh-Grid {
  $accounts = @(Get-Accounts)
  $pmap = @{}
  try { $pmap = Get-BotMap } catch { }
  $grid.Rows.Clear()
  $script:Rows = @()
  foreach ($a in $accounts) {
    $tag = Get-Tag $a.email
    $pidNum = 0
    if ($pmap.ContainsKey($tag)) { $pidNum = [int]$pmap[$tag] }
    $status = "stopped"; $pidTxt = ""
    if ($pidNum -gt 0) { $status = "running"; $pidTxt = "$pidNum" }
    $grid.Rows.Add($a.email, $status, $pidTxt, [bool]$a.enabled, "", "", "", "", "") | Out-Null
    $script:Rows += [pscustomobject]@{ email=$a.email; tag=$tag; rowIndex=$grid.Rows.Count-1 }
  }
  if ($grid.Rows.Count -gt 0 -and $grid.CurrentRow -eq $null) { $grid.Rows[0].Selected = $true }
  Refresh-Econ
}

# True when the log box is scrolled to its last line.
function Test-LogAtEnd {
  try {
    if ($txtLog.TextLength -eq 0) { return $true }
    $pt = New-Object System.Drawing.Point(2, [Math]::Max(2, $txtLog.ClientSize.Height - 4))
    $idx = $txtLog.GetCharIndexFromPosition($pt)
    $lastVisible = $txtLog.GetLineFromCharIndex($idx)
    $lastLine = [Math]::Max(0, $txtLog.Lines.Count - 1)
    return ($lastVisible -ge ($lastLine - 1))
  } catch { return $true }
}

# Show the last lines of the given account's log. Only re-fills the box when the
# file actually changed, so the user's scroll position is not reset every tick.
$script:LogTag = ""
$script:LogStamp = ""
function Show-Log([string]$tag) {
  $f = Join-Path $script:Root "logs\$tag.log"
  if (-not (Test-Path -LiteralPath $f)) {
    if ($script:LogTag -ne $tag -or $script:LogStamp -ne "none") {
      $txtLog.Text = "(no log yet for $tag)"
      $script:LogTag = $tag; $script:LogStamp = "none"
    }
    return
  }
  $fi = Get-Item -LiteralPath $f
  $stamp = "{0}|{1}" -f $fi.Length, $fi.LastWriteTimeUtc.Ticks
  if ($script:LogTag -eq $tag -and $script:LogStamp -eq $stamp) { return }
  $atEnd = $true
  if ($script:LogTag -eq $tag) { $atEnd = Test-LogAtEnd }
  $script:LogTag = $tag; $script:LogStamp = $stamp
  if (-not $atEnd) { return }   # user scrolled up: leave the view alone until they return to the bottom
  $lines = @(Get-Content -LiteralPath $f -Tail 60)
  $txtLog.Text = ($lines -join "`r`n")
  $txtLog.SelectionStart = $txtLog.Text.Length
  $txtLog.ScrollToCaret()
}

# Re-read accounts from disk into the grid but keep the current selection.
function Refresh-Selected([string]$tag) {
  Refresh-Grid
  for ($i = 0; $i -lt $script:Rows.Count; $i++) {
    if ($script:Rows[$i].tag -eq $tag) { $grid.ClearSelection(); $grid.Rows[$i].Selected = $true; $grid.CurrentCell = $grid.Rows[$i].Cells[0]; break }
  }
}

function Get-SelectedAccount {
  if ($grid.CurrentRow -eq $null) { return $null }
  $i = $grid.CurrentRow.Index
  if ($i -lt 0 -or $i -ge $script:Rows.Count) { return $null }
  $email = $script:Rows[$i].email
  foreach ($a in (Get-Accounts)) { if ($a.email -eq $email) { return $a } }
  return $null
}

# ---------- events ----------
$grid.add_SelectionChanged({
  try {
    if ($grid.CurrentRow -eq $null) { return }
    $r = Get-TagOfRow $grid.CurrentRow.Index
    if ($r) { Show-Log $r.tag; Load-Editor $r.email; Update-Portrait $r.tag }
  } catch { Set-Msg $_.Exception.Message }
})

$grid.add_CellDoubleClick({
  try {
    $a = Get-SelectedAccount
    if ($a) { Start-One $a -Fresh; Refresh-Selected (Get-Tag $a.email) }
  } catch { Set-Msg $_.Exception.Message }
})

$grid.add_CurrentCellDirtyStateChanged({
  if ($grid.IsCurrentCellDirty) { $grid.CommitEdit([System.Windows.Forms.DataGridViewDataErrorContexts]::Commit) }
})

$grid.add_CellValueChanged({
  param($s, $e)
  try {
    if ($e.RowIndex -lt 0 -or $e.ColumnIndex -ne 3) { return }
    $email = $script:Rows[$e.RowIndex].email
    $val = [bool]$grid.Rows[$e.RowIndex].Cells[3].Value
    $list = @(Get-Accounts)
    foreach ($a in $list) { if ($a.email -eq $email) { $a.enabled = $val } }
    Save-Accounts $list
    Set-Msg ("$email enabled=" + $val)
  } catch { Set-Msg $_.Exception.Message }
})

function PropOf($o, [string]$name) {
  if ($o -and ($o.PSObject.Properties.Name -contains $name)) { return $o.$name }
  return $null
}

function SellFile([string]$tag) { return (Join-Path $script:Root "sell_$tag.txt") }

function Load-Sell([string]$tag) {
  $f = SellFile $tag
  if (-not (Test-Path -LiteralPath $f)) { $txtSell.Text = ""; return }
  $ids = @()
  foreach ($ln in (Get-Content -LiteralPath $f -ErrorAction SilentlyContinue)) {
    $t = ("$ln").Trim()
    if ($t -match '^\d+$') { $ids += $t }
  }
  $txtSell.Text = ($ids -join ",")
}

function Save-Sell([string]$tag, [string]$text) {
  $ids = @()
  foreach ($p in ($text -split '[,\s]+')) {
    if ($p -match '^\d+$') { $ids += $p }
  }
  if ($ids.Count -eq 0) {
    $f = SellFile $tag
    if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
    return 0
  }
  Set-Content -LiteralPath (SellFile $tag) -Value $ids -Encoding ascii
  return $ids.Count
}

# ---------- release under-S switch (per account flag file read by bot.ps1) ----------
function ReleaseFlag([string]$tag) { return (Join-Path $script:Root "release_$tag.txt") }
function Set-ReleaseFlag([string]$tag, [bool]$on) {
  $f = ReleaseFlag $tag
  if ($on) { Set-Content -LiteralPath $f -Value "1" -Encoding ascii -NoNewline }
  elseif (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
}
function Load-Release([string]$tag) {
  $on = Test-Path -LiteralPath (ReleaseFlag $tag)
  $btnRelLow.BackColor = $(if ($on) { [System.Drawing.Color]::LightGreen } else { [System.Drawing.SystemColors]::Control })
}

# ---------- sell picker: tick monsters from the last save snapshot ----------
$script:GRADE = @('F','E','D','C','B','A','S','SS','SSS')
function Get-SellCands([string]$tag) {
  $snap = Get-SaveOf $tag
  if (-not $snap -or -not $snap.creatures) { return @() }
  $out = @()
  foreach ($c in @($snap.creatures)) {
    if ($c.locked -eq $true) { continue }
    if ($c.in_squad -eq $true) { continue }
    if ($snap.training -contains [int]$c.id) { continue }
    $rk = [int]$c.rank; $stg = [int]$c.stage
    $g = ''
    if ($rk -ge 0 -and $rk -lt $script:GRADE.Count) { $g = $script:GRADE[$rk] }
    $price = 0
    if ($stg -ge 3 -and ($rk -eq 6 -or $rk -eq 7) -and $stg -le 5) {
      if ($rk -eq 6 -and $stg -eq 3) { $price = 250000 }
      elseif ($rk -eq 6 -and $stg -eq 4) { $price = 350000 }
      elseif ($rk -eq 7 -and $stg -eq 3) { $price = 500000 }
      elseif ($rk -eq 7 -and $stg -eq 4) { $price = 750000 }
    }
    $out += [pscustomobject]@{ id = [int]$c.id; grade = $g; stage = $stg; price = $price }
  }
  return @($out | Sort-Object -Property @{Expression='price';Descending=$true}, @{Expression='grade';Descending=$true}, id)
}
function Show-SellPicker([string]$tag) {
  $cands = @(Get-SellCands $tag)
  if ($cands.Count -eq 0) { Set-Msg "[$tag] no sellable monsters in last save snapshot (run the bot once)"; return }
  $cur = @{}
  $sf = SellFile $tag
  if (Test-Path -LiteralPath $sf) {
    foreach ($ln in (Get-Content -LiteralPath $sf -ErrorAction SilentlyContinue)) { $t = ("$ln").Trim(); if ($t -match '^\d+$') { $cur[[int]$t] = $true } }
  }
  $dlg = New-Object System.Windows.Forms.Form
  $dlg.Text = "Pick monsters to sell - $tag"; $dlg.Size = New-Object System.Drawing.Size -ArgumentList @(420, 480)
  $dlg.StartPosition = 'CenterParent'; $dlg.FormBorderStyle = 'FixedDialog'; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
  $lv = New-Object System.Windows.Forms.ListView
  $lv.Location = New-Object System.Drawing.Point -ArgumentList @(12, 12); $lv.Size = New-Object System.Drawing.Size -ArgumentList @(384, 380)
  $lv.View = 'Details'; $lv.CheckBoxes = $true; $lv.FullRowSelect = $true; $lv.GridLines = $true
  [void]$lv.Columns.Add('id', 70); [void]$lv.Columns.Add('grade', 60); [void]$lv.Columns.Add('stage', 55); [void]$lv.Columns.Add('price', 90)
  foreach ($c in $cands) {
    $it = New-Object System.Windows.Forms.ListViewItem ([string]$c.id)
    [void]$it.SubItems.Add($c.grade); [void]$it.SubItems.Add([string]$c.stage)
    [void]$it.SubItems.Add($(if ($c.price -gt 0) { "$($c.price)" } else { "-" }))
    $it.Tag = [int]$c.id
    if ($cur.ContainsKey([int]$c.id)) { $it.Checked = $true }
    [void]$lv.Items.Add($it)
  }
  $btnAll = New-Object System.Windows.Forms.Button
  $btnAll.Text = "Check all"; $btnAll.Location = New-Object System.Drawing.Point -ArgumentList @(12, 400); $btnAll.Size = New-Object System.Drawing.Size -ArgumentList @(90, 28)
  $btnNone = New-Object System.Windows.Forms.Button
  $btnNone.Text = "Uncheck all"; $btnNone.Location = New-Object System.Drawing.Point -ArgumentList @(110, 400); $btnNone.Size = New-Object System.Drawing.Size -ArgumentList @(90, 28)
  $btnOk = New-Object System.Windows.Forms.Button
  $btnOk.Text = "Save list"; $btnOk.Location = New-Object System.Drawing.Point -ArgumentList @(210, 400); $btnOk.Size = New-Object System.Drawing.Size -ArgumentList @(90, 28)
  $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
  $btnCan = New-Object System.Windows.Forms.Button
  $btnCan.Text = "Cancel"; $btnCan.Location = New-Object System.Drawing.Point -ArgumentList @(306, 400); $btnCan.Size = New-Object System.Drawing.Size -ArgumentList @(90, 28)
  $btnCan.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
  $dlg.Controls.AddRange(@($lv, $btnAll, $btnNone, $btnOk, $btnCan))
  $dlg.AcceptButton = $btnOk; $dlg.CancelButton = $btnCan
  $btnAll.add_Click({ foreach ($it in $lv.Items) { $it.Checked = $true } })
  $btnNone.add_Click({ foreach ($it in $lv.Items) { $it.Checked = $false } })
  $res = $dlg.ShowDialog($form)
  if ($res -eq [System.Windows.Forms.DialogResult]::OK) {
    $ids = @()
    foreach ($it in $lv.Items) { if ($it.Checked) { $ids += [string]$it.Tag } }
    $n = Save-Sell $tag ($ids -join ',')
    Load-Sell $tag
    Set-Msg ("[{0}] sell list saved: {1} id(s)" -f $tag, $n)
  }
  $dlg.Dispose()
}

# Fill the editor fields from the selected account.
function Load-Editor([string]$email) {
  $txtLog2 = $null
  foreach ($a in @(Get-Accounts)) {
    if ($a.email.ToLower() -ne $email.ToLower()) { continue }
    $lblSelEm.Text = "Selected:"
    Ph-Set $txtEdEm ([string]$a.email)
    Ph-Set $txtEdPw ([string]$a.password)
    Ph-Set $txtEdPx ([string](PropOf $a 'proxy'))
    Load-Sell (Get-Tag $a.email)
    # transfer target list: everyone else
    $cmbXfer.Items.Clear()
    foreach ($b in @(Get-Accounts)) {
      if ($b.email.ToLower() -ne $a.email.ToLower()) { [void]$cmbXfer.Items.Add([string]$b.email) }
    }
    if ($cmbXfer.Items.Count -gt 0 -and $cmbXfer.SelectedIndex -lt 0) { $cmbXfer.SelectedIndex = 0 }
    return
  }
}

$btnEdSave.add_Click({
  try {
    $a = Get-SelectedAccount
    if (-not $a) { Set-Msg "Select an account first"; return }
    $em = (Ph-Value $txtEdEm).Trim()
    $pw = Ph-Value $txtEdPw
    $px = (Ph-Value $txtEdPx).Trim()
    if ($em -eq "") { Set-Msg "Email cannot be empty"; return }
    $list = @(Get-Accounts)
    $hit = $null
    foreach ($x in $list) { if ($x.email.ToLower() -eq $a.email.ToLower()) { $hit = $x } }
    if (-not $hit) { Set-Msg "account not found"; return }
    foreach ($x in $list) {
      if (($x -ne $hit) -and $x.email.ToLower() -eq $em.ToLower()) { Set-Msg "$em already in the list"; return }
    }
    $hit.email = $em
    if ($pw -ne "") { $hit.password = $pw }
    if ($hit.PSObject.Properties.Name -contains 'proxy') { $hit.proxy = $px }
    else { $hit | Add-Member -NotePropertyName proxy -NotePropertyValue $px -Force }
    Save-Accounts $list
    $n = Save-Sell (Get-Tag $em) (Ph-Value $txtSell)
    Refresh-Selected (Get-Tag $em)
    Set-Msg "[$em] saved (proxy=" + $(if ($px) { $px } else { "direct" }) + ", sell ids=$n)"
  } catch { Set-Msg $_.Exception.Message }
})

$btnEdPxTest.add_Click({
  try {
    $px = (Ph-Value $txtEdPx).Trim()
    if ($px -eq "") { Set-Msg "proxy is blank: connections go direct"; return }
    Set-Msg "testing proxy $px ..."
    $form.Refresh()
    $err = Test-Proxy $px
    if (-not $err) { Set-Msg "proxy OK: $px" } else { Set-Msg ("proxy FAILED: {0} ({1})" -f $px, $err) }
  } catch { Set-Msg $_.Exception.Message }
})

$btnSellLoad.add_Click({
  try {
    $a = Get-SelectedAccount
    if (-not $a) { Set-Msg "Select an account first"; return }
    $n = Save-Sell (Get-Tag $a.email) (Ph-Value $txtSell)
    Load-Sell (Get-Tag $a.email)
    Load-Release (Get-Tag $a.email)
    Set-Msg ("[{0}] sell list saved: {1} id(s)" -f $a.email, $n)
  } catch { Set-Msg $_.Exception.Message }
})

$btnRelLow.add_Click({
  try {
    $a = Get-SelectedAccount
    if (-not $a) { Set-Msg "Select an account first"; return }
    $tag = Get-Tag $a.email
    $on = -not (Test-Path -LiteralPath (ReleaseFlag $tag))
    Set-ReleaseFlag $tag $on
    Load-Release $tag
    Set-Msg ("[{0}] release under-S: {1}" -f $tag, $(if ($on) { "ON (next loop releases below-S, non-squad creatures)" } else { "off" }))
  } catch { Set-Msg $_.Exception.Message }
})

$btnSellPick.add_Click({
  try {
    $a = Get-SelectedAccount
    if (-not $a) { Set-Msg "Select an account first"; return }
    Show-SellPicker (Get-Tag $a.email)
  } catch { Set-Msg $_.Exception.Message }
})

function Get-SaveOf([string]$tag) {
  $f = Join-Path $script:Root "logs\$tag.lastsave.json"
  if (-not (Test-Path -LiteralPath $f)) { return $null }
  try { return (Get-Content -LiteralPath $f -Raw | ConvertFrom-Json) } catch { return $null }
}

# species art hashes: "<species>_<variant>" -> asset hash written as 'sp_v'='hash';... (see logs of the recon)
$script:ArtHashRaw = @'
'armadillo_1'='3a9KCNBg';'armadillo_2'='BBlIQoZT';'armadillo_3c'='DUUY6OXn';'armadillo_3m'='B3zvu_0U';'armadillo_3r'='BnMZan9D';'bear_1'='DIkOhRr6';'bear_2'='CQ81kYus';'bear_3c'='CSZHodUa';'bear_3m'='CqnCrvkN';'bear_3r'='CcGLSfS0';'beetle_1'='CmtmEMj7';'beetle_2'='8nrLdVHF';'beetle_3c'='BQXvc8NX';'beetle_3m'='DHkh3oca';'beetle_3r'='Dtya0ZIl';'boar_1'='CVJ45EFB';'boar_2'='CpmbQyfa';'boar_3c'='Dpg0KT5D';'boar_3m'='iAJjayvC';'boar_3r'='emwGCEVj';'cactus_1'='C_QzOnuR';'cactus_2'='B-yVe_Bb';'cactus_3c'='D4IqumAW';'cactus_3m'='Bbklc4pf';'cactus_3r'='ChBK1VLr';'dragon_1'='DKbs9j9f';'dragon_2'='92PBWQdq';'dragon_3c'='CicUFi_c';'dragon_3m'='9uWP9kYo';'dragon_3r'='DensGjdR';'fox_1'='BOVwgRQf';'fox_2'='DlQ7xO4V';'fox_3c'='BxSwuGnY';'fox_3m'='C1eXqNQw';'fox_3r'='B1kLmlBv';'lynx_1'='C7LW-abC';'lynx_2'='BnIxJtHR';'lynx_3c'='XenNL5MG';'lynx_3m'='BTGtKjDE';'lynx_3r'='SwnQUegc';'mushroom_1'='C24EoLix';'mushroom_2'='BWupE3Fy';'mushroom_3c'='B2JgVCIx';'mushroom_3m'='BNMrinm2';'mushroom_3r'='y2HMDgp3';'ore_1'='BI8WfyvK';'ore_2'='JA-cU4vF';'ore_3c'='BFkcjLDI';'ore_3m'='BjqK-2uT';'ore_3r'='o6DtvlbV';'owl_1'='Cujdctnb';'owl_2'='CmK4Nxgl';'owl_3c'='CR1lfdML';'owl_3m'='DbGaZxL4';'owl_3r'='BvQTPsxs';'slime_1'='psN1-ZsZ';'slime_2'='BuO0oOns';'slime_3c'='BvLWoiZL';'slime_3m'='Bi3LYxDH';'slime_3r'='D-xnPRGF';'spider_1'='CYKRUPG7';'spider_2'='3-CCKcx-';'spider_3c'='FyME_APK';'spider_3m'='CrX4Tx1Z';'spider_3r'='ClHr2bX3';'wisp_1'='CqwAM_Py';'wisp_2'='Brn8BpeH';'wisp_3c'='Dlp5p61S';'wisp_3m'='LUbFP5DD';'wisp_3r'='CdxTiXUv';'wolf_1'='gwRqYzSY';'wolf_2'='HLxlFmgC';'wolf_3c'='9GdRIBBJ';'wolf_3m'='DeG72KGH';'wolf_3r'='CC7VNzU3';'yeti_1'='BFskhnaL';'yeti_2'='qDCQXWkL';'yeti_3c'='C-2zjHHD';'yeti_3m'='BS4hB_Y9';'yeti_3r'='DgvsB1VH'
'@
$script:ArtHash = @{}
foreach ($pair in ($script:ArtHashRaw -split ';')) { $i = $pair.IndexOf('='); if ($i -gt 0) { $script:ArtHash[$pair.Substring(0, $i).Trim("'")] = $pair.Substring($i + 1).Trim("'") } }

function Get-ArtVariant([int]$stage, [int]$final) {
  if ($stage -le 1) { return '_1' }
  if ($stage -eq 2) { return '_2' }
  if ($final -eq 1) { return '_3r' }
  if ($final -eq 2) { return '_3m' }
  return '_3c'
}

# Downloads the webp once, converts to PNG under logs\portraits, returns the PNG path or $null.
function Get-PortraitPath([string]$species, [int]$stage, [int]$final) {
  $sp = ([string]$species).ToLower()
  if (-not $sp) { return $null }
  $v = Get-ArtVariant $stage $final
  $hash = $script:ArtHash["$sp$v"]
  if (-not $hash) { return $null }
  $dir = Join-Path $script:Root 'logs\portraits'
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $png = Join-Path $dir "$sp$v.png"
  if (Test-Path -LiteralPath $png) { return $png }
  $tmp = Join-Path $dir "$sp$v.webp"
  try {
    $url = "https://arcadia.idles.online/assets/$sp$v-$hash.webp"
    Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing -TimeoutSec 25
    $fs = [IO.File]::OpenRead($tmp)
    try {
      $dec = [Windows.Media.Imaging.BitmapDecoder]::Create($fs, [Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat, [Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
      $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
      $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($dec.Frames[0]))
      $out = [IO.File]::Create($png)
      try { $enc.Save($out) } finally { $out.Close() }
    } finally { $fs.Close() }
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
  } catch { return $null }
  if (Test-Path -LiteralPath $png) { return $png }
  return $null
}

# Re-picks the best creature only when the account's snapshot file changed.
$script:PortTag = ""
$script:PortStamp = ""
function Update-Portrait([string]$tag) {
  $f = Join-Path $script:Root "logs\$tag.lastsave.json"
  $stamp = "none"
  if (Test-Path -LiteralPath $f) {
    try { $fi = Get-Item -LiteralPath $f; $stamp = "{0}|{1}" -f $fi.Length, $fi.LastWriteTimeUtc.Ticks } catch { }
  }
  if ($script:PortTag -eq $tag -and $script:PortStamp -eq $stamp) { return }
  $script:PortTag = $tag; $script:PortStamp = $stamp
  Set-Portrait $tag
}

# Picks the best rank>=7 creature of the account and shows name/trait/portrait.
function Set-Portrait([string]$tag) {
  $snap = $null
  try { $snap = Get-SaveOf $tag } catch { }
  $best = $null
  if ($snap -and $snap.creatures) {
    foreach ($c in @($snap.creatures)) {
      if ([int]$c.rank -lt 7) { continue }
      if (-not $best) { $best = $c; continue }
      if (([int]$c.rank -gt [int]$best.rank) -or (([int]$c.rank -eq [int]$best.rank) -and ([int]$c.level -gt [int]$best.level))) { $best = $c }
    }
  }
  try { $picSss.Image = $null } catch { }
  if (-not $best) {
    $lblSssName.Text = "-"
    if ($tag) { $lblSssTrait.Text = "No SSS creature yet for $tag" } else { $lblSssTrait.Text = "Select an account" }
    return
  }
  $grades = @('F','E','D','C','B','A','S','SS','SSS')
  $grade = $grades[[Math]::Min(8, [Math]::Max(0, [int]$best.rank))]
  $tr = "no"
  if ($snap.training) { foreach ($tid in @($snap.training)) { if ([int]$tid -eq [int]$best.id) { $tr = "yes" } } }
  $lblSssName.Text = ("{0}  [{1}]`r`n{2} / {3}`r`nLv {4}  St {5}  F {6}" -f $best.name, $grade, $best.species, $best.element, $best.level, $best.stage, $best.final)
  $lblSssTrait.Text = ("Trait: {0}`r`nIn squad: {1}   Training: {2}" -f $best.trait, $best.in_squad, $tr)
  $png = $null
  try { $png = Get-PortraitPath ([string]$best.species) ([int]$best.stage) ([int]$best.final) } catch { }
  if ($png) {
    try {
      $bytes = [IO.File]::ReadAllBytes($png)
      $ms = New-Object System.IO.MemoryStream(,$bytes)
      $picSss.Image = [System.Drawing.Image]::FromStream($ms)
    } catch { $lblSssTrait.Text += "`r`n(portrait failed to load)" }
  } else {
    $lblSssTrait.Text += "`r`n(no portrait art)"
  }
}

# Full list of the account's SSS creatures (rank >= 7) with traits and art.
function Show-SssList([string]$tag) {
  $snap = Get-SaveOf $tag
  if (-not $snap) { Set-Msg "[$tag] no saved state yet"; return }
  $list = @()
  if ($snap.creatures) { $list = @($snap.creatures | Where-Object { [int]$_.rank -ge 8 } | Sort-Object @{Expression={[int]$_.rank};Descending=$true},@{Expression={[int]$_.level};Descending=$true},@{Expression={[int]$_.id}}) }
  $train = @()
  if ($snap.training) { $train = @($snap.training | ForEach-Object { [int]$_ }) }
  $dlg = New-Object System.Windows.Forms.Form
  $dlg.Text = "SSS creatures - $tag ($($list.Count))"
  $dlg.Size = New-Object System.Drawing.Size -ArgumentList @(820, 460)
  $dlg.StartPosition = 'CenterParent'
  $dlg.BackColor = [System.Drawing.Color]::White
  $dlg.Font = $form.Font
  $lv = New-Object System.Windows.Forms.ListView
  $lv.Location = New-Object System.Drawing.Point -ArgumentList @(12, 12)
  $lv.Size = New-Object System.Drawing.Size -ArgumentList @(600, 396)
  $lv.Anchor = 'Top,Bottom,Left,Right'
  $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.GridLines = $true; $lv.HideSelection = $false
  foreach ($col in @(@('grade', 52), @('name', 110), @('species', 90), @('element', 70), @('trait', 100), @('lvl', 45), @('stage', 45), @('squad', 50), @('training', 60))) { [void]$lv.Columns.Add($col[0], [int]$col[1]) }
  foreach ($c in $list) {
    $rk = [Math]::Min(8, [Math]::Max(0, [int]$c.rank))
    $it = New-Object System.Windows.Forms.ListViewItem ([string]$script:GRADE[$rk])
    [void]$it.SubItems.Add([string]$c.name)
    [void]$it.SubItems.Add([string]$c.species)
    [void]$it.SubItems.Add([string]$c.element)
    [void]$it.SubItems.Add([string]$c.trait)
    [void]$it.SubItems.Add([string]$c.level)
    [void]$it.SubItems.Add(("{0}/{1}" -f $c.stage, $c.final))
    [void]$it.SubItems.Add($(if ($c.in_squad -eq $true) { 'yes' } else { '-' }))
    [void]$it.SubItems.Add($(if ($train -contains [int]$c.id) { 'yes' } else { '-' }))
    $it.Tag = $c
    [void]$lv.Items.Add($it)
  }
  $pic = New-Object System.Windows.Forms.PictureBox
  $pic.Location = New-Object System.Drawing.Point -ArgumentList @(624, 12)
  $pic.Size = New-Object System.Drawing.Size -ArgumentList @(168, 168)
  $pic.Anchor = 'Top,Right'
  $pic.BackColor = $C_Bg
  $pic.SizeMode = 'Zoom'
  $lbl = New-Object System.Windows.Forms.Label
  $lbl.Location = New-Object System.Drawing.Point -ArgumentList @(624, 188)
  $lbl.Size = New-Object System.Drawing.Size -ArgumentList @(168, 220)
  $lbl.Anchor = 'Top,Bottom,Right'
  $lbl.ForeColor = $C_Ink
  $lbl.Text = "Select a creature"
  $lv.add_SelectedIndexChanged({
    try {
      if ($lv.SelectedItems.Count -lt 1) { return }
      $c = $lv.SelectedItems[0].Tag
      $lbl.Text = ("{0}`r`n{1} / {2}`r`nTrait: {3}`r`nLv {4}  St {5}  F {6}`r`nid {7}" -f $c.name, $c.species, $c.element, $c.trait, $c.level, $c.stage, $c.final, $c.id)
      $pic.Image = $null
      $png = $null
      try { $png = Get-PortraitPath ([string]$c.species) ([int]$c.stage) ([int]$c.final) } catch { }
      if ($png) {
        $bytes = [IO.File]::ReadAllBytes($png)
        $ms = New-Object System.IO.MemoryStream(,$bytes)
        $pic.Image = [System.Drawing.Image]::FromStream($ms)
      }
    } catch { }
  })
  $dlg.Controls.Add($lv); $dlg.Controls.Add($pic); $dlg.Controls.Add($lbl)
  if ($lv.Items.Count -gt 0) { $lv.Items[0].Selected = $true } else { $lbl.Text = "No SSS creature yet for $tag" }
  [void]$dlg.ShowDialog($form)
  $dlg.Dispose()
}

$grid.add_CellClick({
  param($s, $e)
  try {
    if ($e.RowIndex -lt 0 -or $e.ColumnIndex -ne 4) { return }
    if ($e.RowIndex -ge $script:Rows.Count) { return }
    Show-SssList $script:Rows[$e.RowIndex].tag
  } catch { Set-Msg $_.Exception.Message }
})

# ---------- SSS/coins totals + notifications ----------
$script:Seen = @{}   # tag -> @{ sss = [int]; noRopes = [bool] }
$notify = New-Object System.Windows.Forms.NotifyIcon
$notify.Icon = [System.Drawing.SystemIcons]::Application
$notify.Text = "Arcadia Kit"
$notify.Visible = $true

function Send-Alert([string]$tag, [string]$text, [string]$title) {
  try {
    $notify.BalloonTipTitle = $title
    $notify.BalloonTipText = "[$tag] $text"
    $notify.ShowBalloonTip(5000)
  } catch { }
  Set-Msg ("[{0}] {1}" -f $tag, $text)
}

# One WMI scan for all bots, cached while the powershell pid set is unchanged.
# Get-Process is ~10ms; the WMI CommandLine scan is ~250ms.
$script:BotMap = @{}
$script:BotPids = ""
function Get-BotMap {
  $pids = @(Get-Process -Name powershell -ErrorAction SilentlyContinue | ForEach-Object { $_.Id } | Sort-Object)
  $key = ($pids -join ",")
  if ($key -eq $script:BotPids) { return $script:BotMap }
  $script:BotPids = $key
  $script:BotMap = Get-BotProcessMap
  return $script:BotMap
}

# Coins/hour per tag, same model as the game's own rate meter (index-C3OSRSL9.js):
# keep the positive coin gains seen in the last hour, and the wall time actually
# covered by consecutive samples (gaps over 2 minutes are not counted). Needs at
# least 60 s of covered time before a rate is shown.
$script:CoinRate = @{}   # tag -> @{ coins = [double]; ticks = [long]; points = @(); rate = [double] }

function Get-CoinsPerHour([string]$tag, [double]$coins, $snap) {
  $at = [string](PropOf $snap 'at')
  $ticks = 0
  try { if ($at) { $ticks = [DateTime]::ParseExact($at, 'yyyy-MM-dd HH:mm:ss', $null).Ticks } } catch { }
  if ($ticks -le 0) { return $null }
  $prev = $script:CoinRate[$tag]
  # a longer gap (bot stopped, GUI restarted) restarts the window
  if ($prev) {
    $gapHrs = ($ticks - $prev.ticks) / 36000000000.0
    if ($gapHrs -lt 0 -or $gapHrs -gt (120.0 / 3600.0)) { $prev = $null }
  }
  if (-not $prev) {
    $script:CoinRate[$tag] = @{ coins = $coins; ticks = $ticks; rate = $null; points = @(,@($ticks, 0.0, 0.0)) }
    return $null
  }
  if ($ticks -eq $prev.ticks) { return $prev.rate }
  $gain = 0.0
  if ($coins -gt $prev.coins) { $gain = $coins - $prev.coins }
  $pts = @($prev.points)
  $pts += ,@($ticks, $gain, $gapHrs)
  $cut = $ticks - [long]36000000000
  $pts = @($pts | Where-Object { $_[0] -ge $cut })
  $spanHrs = 0.0
  $sumGain = 0.0
  foreach ($q in $pts) { $spanHrs += [double]$q[2]; $sumGain += [double]$q[1] }
  $rate = $null
  if ($spanHrs -ge (60.0 / 3600.0) -and $spanHrs -gt 0) {
    $rate = $sumGain / $spanHrs
    if ($rate -lt 0) { $rate = 0 }
  }
  $script:CoinRate[$tag] = @{ coins = $coins; ticks = $ticks; rate = $rate; points = $pts }
  return $rate
}

function Refresh-Econ {
  [int]$totSss = 0; [double]$totCoins = 0; [double]$totEther = 0; [int]$totEth = 0
  [double]$totRate = 0.0; [int]$rateCount = 0
  foreach ($r in $script:Rows) {
    if ($r.rowIndex -lt 0 -or $r.rowIndex -ge $grid.Rows.Count) { continue }
    $row = $grid.Rows[$r.rowIndex]
    $snap = Get-SaveOf $r.tag
    if (-not $snap) {
      $row.Cells[4].Value = ""; $row.Cells[5].Value = ""; $row.Cells[6].Value = ""
      $row.Cells[7].Value = ""; $row.Cells[8].Value = ""
      continue
    }
    $coins = [double](PropOf $snap 'coins')
    if ($null -eq (PropOf $snap 'coins')) { $coins = 0 }
    $row.Cells[5].Value = $coins.ToString("N0")
    $totCoins += $coins

    $ether = [double](PropOf $snap 'ether')
    if ($null -eq (PropOf $snap 'ether')) { $ether = 0 }
    $row.Cells[6].Value = $ether.ToString("N0")
    $totEther += $ether

    $eth = [int](PropOf $snap 'ethereals')
    $totEth += $eth

    $rp = @([int](PropOf $snap 'ropes'), [int](PropOf $snap 'ropes2'), [int](PropOf $snap 'ropes3'))
    $row.Cells[7].Value = ("{0}/{1}/{2}" -f $rp[0], $rp[1], $rp[2])
    $noRopes = (($rp[0] + $rp[1] + $rp[2]) -eq 0)

    $rate = $null
    try { $rate = Get-CoinsPerHour $r.tag $coins $snap } catch { }
    if ($null -ne $rate) {
      $row.Cells[8].Value = ([double]$rate).ToString("N0")
      $totRate += [double]$rate; $rateCount++
    } else {
      $row.Cells[8].Value = "-"
    }

    $sss = [int](PropOf $snap 'sss')
    $totSss += $sss
    $prev = $script:Seen[$r.tag]
    $shown = "$sss"
    if ($prev) {
      if ($sss -gt $prev.sss) {
        $delta = $sss - $prev.sss
        $shown = "+$delta"
        Send-Alert $r.tag ("SSS Grade caught! (in bag: $sss)") "SSS Grade catch"
      }
      elseif ($sss -lt $prev.sss) { $shown = "$sss" }
      if ($noRopes -and -not $prev.noRopes) { Send-Alert $r.tag "Out of ropes" "Out of ropes" }
    }
    $row.Cells[4].Value = $shown
    $script:Seen[$r.tag] = @{ sss = $sss; noRopes = $noRopes }
  }
  $rateTxt = "-"
  if ($rateCount -gt 0) { $rateTxt = $totRate.ToString("N0") + "/h" }
  $lblTotals.Text = ("Total SSS: {0}    Total Coins: {1}    Total Ether: {2}    Ethereals: {3}    Coins/h: {4}" -f $totSss, $totCoins.ToString("N0"), $totEther.ToString("N0"), $totEth, $rateTxt)
}

$btnXfer.add_Click({
  try {
    $a = Get-SelectedAccount
    if (-not $a) { Set-Msg "Select an account first"; return }
    if ($cmbXfer.SelectedItem -eq $null) { Set-Msg "Pick a target account"; return }
    $to = [string]$cmbXfer.SelectedItem
    if ($to.ToLower() -eq $a.email.ToLower()) { Set-Msg "Source and target are the same account"; return }
    $amt = 0
    if (-not [int64]::TryParse((Ph-Value $txtXferAmt).Trim(), [ref]$amt) -or $amt -le 0) { Set-Msg "Enter a positive ether amount"; return }
    $srcTag = Get-Tag $a.email; $dstTag = Get-Tag $to
    $pm = @{}; try { $pm = Get-BotMap } catch { }
    if ($pm.ContainsKey($srcTag) -or $pm.ContainsKey($dstTag)) {
      Set-Msg "Stop both accounts first (they share one market listing slot otherwise)"; return
    }
    $src = Get-SaveOf $srcTag; $dst = Get-SaveOf $dstTag
    if (-not $src -or -not $dst) { Set-Msg "No saved state yet: run each account once"; return }
    $sc = $src.creatures | Where-Object { $_.locked -ne $true -and $_.in_squad -ne $true -and ([int]$_.id -ne [int]$src.last_creature) } | Select-Object -First 1
    if (-not $sc) { Set-Msg "[$srcTag] has no unlocked creature to list as the carrier"; return }
    if ([double]$src.ether -lt $amt) { Set-Msg ("[{0}] only has {1} ether" -f $srcTag, ([double]$src.ether).ToString("N0")); return }
    $dstAcc = Get-Accounts | Where-Object { $_.email -eq $to } | Select-Object -First 1
    Set-Msg "transferring $amt ether $srcTag -> $dstTag ..."
    $form.Refresh()
    $script:XferBusy = $true
    try {
      $msg = Transfer-Coins -fromEmail $a.email -fromPassword $a.password -fromProxy ([string](PropOf $a 'proxy')) `
                            -toEmail $to -toPassword $dstAcc.password -toProxy ([string](PropOf $dstAcc 'proxy')) `
                            -creatureId ([int]$sc.id) -amount $amt
    } finally { $script:XferBusy = $false }
    Set-Msg $msg
    Refresh-Selected $srcTag
  } catch { Set-Msg $_.Exception.Message }
})

function Start-One($a, [switch]$Fresh) {
  $tag = Get-Tag $a.email
  $pm = @{}; try { $pm = Get-BotMap } catch { }
  if ($pm.ContainsKey($tag)) { Set-Msg "[$tag] already running"; return }
  $r = Start-Account -email $a.email -password $a.password -Loop 0 -HoldSeconds 60 -Fresh ([bool]$Fresh)
  if (-not $r) { Set-Msg "[$tag] no cookie/tab yet - pass Fresh or sign in"; return }
  Set-Msg "[$tag] started pid=$($r.pid)"
}

$btnStart.add_Click({
  try {
    $a = Get-SelectedAccount
    if (-not $a) { Set-Msg "Select an account first"; return }
    Start-One $a -Fresh
    Refresh-Selected (Get-Tag $a.email)
  } catch { Set-Msg $_.Exception.Message }
})

$btnStop.add_Click({
  try {
    $a = Get-SelectedAccount
    if (-not $a) { Set-Msg "Select an account first"; return }
    $tag = Get-Tag $a.email
    Stop-Account $tag
    Set-Msg "[$tag] stop requested (stop file written)"
    Refresh-Selected $tag
  } catch { Set-Msg $_.Exception.Message }
})

$btnStartAll.add_Click({
  try {
    $n = 0
    $pm = @{}; try { $pm = Get-BotMap } catch { }
    foreach ($a in @(Get-Accounts)) {
      if (-not $a.enabled) { continue }
      $tag = Get-Tag $a.email
      if ($pm.ContainsKey($tag)) { continue }
      $r = Start-Account -email $a.email -password $a.password -Loop 0 -HoldSeconds 60 -Fresh $true
      if ($r) { $n++ }
    }
    Set-Msg "started $n account(s)"
    Refresh-Grid
  } catch { Set-Msg $_.Exception.Message }
})

$btnStopAll.add_Click({
  try {
    $n = 0
    $pm = @{}; try { $pm = Get-BotMap } catch { }
    foreach ($a in @(Get-Accounts)) {
      $tag = Get-Tag $a.email
      if ($pm.ContainsKey($tag)) { Stop-Account $tag; $n++ }
    }
    Set-Msg "stop requested for $n account(s)"
    Refresh-Grid
  } catch { Set-Msg $_.Exception.Message }
})

$btnRefresh.add_Click({
  try { Refresh-Grid; Set-Msg "refreshed" } catch { Set-Msg $_.Exception.Message }
})

$btnAdd.add_Click({
  try {
    $em = $txtEm.Text.Trim(); $pw = $txtPw.Text
    if ($em -eq "" -or $pw -eq "") { Set-Msg "Enter email and password"; return }
    $list = @(Get-Accounts)
    foreach ($a in $list) { if ($a.email.ToLower() -eq $em.ToLower()) { Set-Msg "$em already in the list"; return } }
    $list += [pscustomobject]@{ email=$em; password=$pw; main=$false; enabled=$true; note="" }
    Save-Accounts $list
    $txtEm.Text = ""; $txtPw.Text = ""
    Refresh-Grid
    Set-Msg "added $em"
  } catch { Set-Msg $_.Exception.Message }
})

$btnRemove.add_Click({
  try {
    $a = Get-SelectedAccount
    if (-not $a) { Set-Msg "Select an account first"; return }
    $list = @(Get-Accounts | Where-Object { $_.email -ne $a.email })
    Save-Accounts $list
    Refresh-Grid
    Set-Msg "removed $($a.email)"
  } catch { Set-Msg $_.Exception.Message }
})

# ---------- status timer ----------
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.add_Tick({
  try {
    # update only the status/pid cells so selection and edits are not disturbed
    $pmap = @{}
    try { $pmap = Get-BotMap } catch { }
    foreach ($r in $script:Rows) {
      if ($r.rowIndex -lt 0 -or $r.rowIndex -ge $grid.Rows.Count) { continue }
      $pidNum = 0
      if ($pmap.ContainsKey($r.tag)) { $pidNum = [int]$pmap[$r.tag] }
      $row = $grid.Rows[$r.rowIndex]
      if ($pidNum -gt 0) { $row.Cells[1].Value = "running"; $row.Cells[2].Value = "$pidNum" }
      else { $row.Cells[1].Value = "stopped"; $row.Cells[2].Value = "" }
    }
    Refresh-Econ
    if (-not $script:XferBusy -and $grid.CurrentRow -ne $null) { $r = Get-TagOfRow $grid.CurrentRow.Index; if ($r) { Show-Log $r.tag; Update-Portrait $r.tag } }
  } catch { }
})

# ---------- close: stop every bot, then exit ----------
$script:Closing = $false
$script:CloseDeadline = [DateTime]::MinValue
$closeTimer = New-Object System.Windows.Forms.Timer
$closeTimer.Interval = 500
$closeTimer.add_Tick({
  try {
    $pm = @{}; try { $pm = Get-BotMap } catch { }
    $timedOut = ([DateTime]::Now -gt $script:CloseDeadline)
    if ($pm.Count -gt 0 -and -not $timedOut) { return }
    $closeTimer.Stop()
    if ($pm.Count -gt 0) {
      foreach ($t in @($pm.Keys)) { try { Stop-Process -Id ([int]$pm[$t]) -Force -ErrorAction SilentlyContinue } catch { } }
    }
    $script:Closing = $true
    $form.Close()
  } catch {
    $closeTimer.Stop(); $script:Closing = $true; $form.Close()
  }
})

$form.add_FormClosing({
  param($sender, $e)
  if ($script:Closing) { return }
  $pm = @{}
  try { $pm = Get-BotMap } catch { }
  if ($pm.Count -eq 0) { $script:Closing = $true; return }
  $e.Cancel = $true
  foreach ($t in @($pm.Keys)) { try { Stop-Account $t } catch { } }
  $timer.Stop()
  Set-Msg ("closing: waiting for {0} bot(s) to stop..." -f $pm.Count)
  $script:CloseDeadline = [DateTime]::Now.AddSeconds(75)
  $closeTimer.Start()
})

Refresh-Grid
$timer.Start()
[void]$form.ShowDialog()
$timer.Stop()
$closeTimer.Stop()
try { $notify.Visible = $false; $notify.Dispose() } catch { }
try { $script:GuiMutex.ReleaseMutex() } catch { }
