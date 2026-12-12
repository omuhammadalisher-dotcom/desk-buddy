# Desk Buddy - Jarvis PC helper
# Lets your desk buddy open apps, websites and recent VS Code folders, start your coding setup, control media/volume,
# lock this PC, close distraction apps from a fixed list, and take one screenshot when you ask.
# Safety: only the fixed list of actions below can run (no typing, no file access beyond VS Code's recent list, no shell commands),
# every command must be signed with your pairing code, and sleep/shutdown/restart need a "yes" first.
# Commands travel through ntfy.sh (a free message relay) on a secret channel made from your pairing code.

$ErrorActionPreference = 'Continue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Host.UI.RawUI.WindowTitle = 'Desk Buddy - Jarvis'
$src = 'https://raw.githubusercontent.com/omuhammadalisher-dotcom/desk-buddy/main/jarvis.ps1'
$dir = Join-Path $env:LOCALAPPDATA 'DeskBuddy'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$self = Join-Path $dir 'jarvis.ps1'
$cfgPath = Join-Path $dir 'config.json'

function Say($t, $c = 'Gray') { Write-Host ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $t) -ForegroundColor $c }

# ---- install: keep a copy and start with Windows ----
if (-not $PSCommandPath -or $PSCommandPath -ne $self) {
  try { Invoke-WebRequest -UseBasicParsing $src -OutFile $self } catch { Say "Could not save a copy: $($_.Exception.Message)" 'Yellow' }
}
try {
  $lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Desk Buddy Jarvis.lnk'
  if (-not (Test-Path $lnk) -and (Test-Path $self)) {
    $ws = New-Object -ComObject WScript.Shell
    $s = $ws.CreateShortcut($lnk)
    $s.TargetPath = "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
    $s.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Minimized -File `"$self`""
    $s.WindowStyle = 7
    $s.Save()
    Say 'Jarvis will now start by itself when you turn on the PC.' 'Green'
  }
} catch { Say "Could not add to startup: $($_.Exception.Message)" 'Yellow' }

# ---- pairing code ----
$cfg = $null
if (Test-Path $cfgPath) { try { $cfg = Get-Content $cfgPath -Raw | ConvertFrom-Json } catch {} }
if (-not $cfg -or -not $cfg.code) {
  $abc = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'.ToCharArray()
  $rng = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
  $b = New-Object byte[] 12; $rng.GetBytes($b)
  $code = -join ($b | ForEach-Object { $abc[$_ % $abc.Length] })
  $cfg = [pscustomobject]@{ code = $code }
  $cfg | ConvertTo-Json | Set-Content $cfgPath
}
$code = $cfg.code
$sha = [System.Security.Cryptography.SHA256]::Create()
$hex = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($code)) | ForEach-Object { $_.ToString('x2') })
$topic = 'deskbuddy-' + $hex.Substring(0, 24)
$hmac = New-Object System.Security.Cryptography.HMACSHA256 (, [Text.Encoding]::UTF8.GetBytes($code))
function Sign($t) { -join ($hmac.ComputeHash([Text.Encoding]::UTF8.GetBytes($t)) | ForEach-Object { $_.ToString('x2') }) }

Clear-Host
Write-Host ''
Write-Host '   DESK BUDDY - JARVIS IS RUNNING' -ForegroundColor Cyan
Write-Host ''
Write-Host '   Your pairing code:' -ForegroundColor Gray
Write-Host ('   ' + $code.Substring(0,4) + '-' + $code.Substring(4,4) + '-' + $code.Substring(8,4)) -ForegroundColor Yellow
Write-Host ''
Write-Host '   Type it into the buddy: settings > Jarvis (PC control).' -ForegroundColor Gray
Write-Host '   Keep this window open (you can minimise it).' -ForegroundColor Gray
Write-Host ''

# ---- actions (the only things the buddy can do) ----
Add-Type -Namespace DB -Name Keys -MemberDefinition '[DllImport("user32.dll")] public static extern void keybd_event(byte b, byte s, uint f, UIntPtr e);'
Add-Type -Namespace DB -Name Act -MemberDefinition @'
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[StructLayout(LayoutKind.Sequential)] public struct LII { public uint cbSize; public uint dwTime; }
[DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LII p);
public static uint IdleMs() { LII l = new LII(); l.cbSize = (uint)Marshal.SizeOf(l); if (!GetLastInputInfo(ref l)) return 0; return unchecked((uint)Environment.TickCount - l.dwTime); }
'@
# Only the name of the app in front (like "Code") and seconds since the last key or mouse press. No window titles, no keystrokes.
function Activity {
  $app = ''
  try { $procId = [uint32]0; [void][DB.Act]::GetWindowThreadProcessId([DB.Act]::GetForegroundWindow(), [ref]$procId); if ($procId) { $app = (Get-Process -Id $procId -ErrorAction Stop).ProcessName } } catch { }
  $idle = [math]::Floor([DB.Act]::IdleMs() / 1000)
  return "app=$app;idle=$idle"
}
function Key([byte]$vk, [int]$n = 1) { for ($i = 0; $i -lt $n; $i++) { [DB.Keys]::keybd_event($vk, 0, 0, [UIntPtr]::Zero); [DB.Keys]::keybd_event($vk, 0, 2, [UIntPtr]::Zero); Start-Sleep -Milliseconds 30 } }
function Open-First($list) {
  foreach ($p in $list) {
    try {
      if ($p -match '^[a-z\-]+:' -or $p -notmatch '\\') { Start-Process $p -ErrorAction Stop; return $true }
      if (Test-Path $p) { Start-Process $p -ErrorAction Stop; return $true }
    } catch {}
  }
  return $false
}
$apps = [ordered]@{
  'vs code'      = @("$env:LOCALAPPDATA\Programs\Microsoft VS Code\Code.exe", "$env:ProgramFiles\Microsoft VS Code\Code.exe", 'code')
  'chrome'       = @('chrome')
  'edge'         = @('msedge')
  'firefox'      = @('firefox')
  'file explorer'= @('explorer')
  'notepad'      = @('notepad')
  'calculator'   = @('calc')
  'terminal'     = @('wt', 'powershell')
  'settings'     = @('ms-settings:')
  'task manager' = @('taskmgr')
  'spotify'      = @("$env:APPDATA\Spotify\Spotify.exe", 'spotify:')
  'discord'      = @("$env:LOCALAPPDATA\Discord\Update.exe")
  'notion'       = @("$env:LOCALAPPDATA\Programs\Notion\Notion.exe", 'https://www.notion.so')
  'claude'       = @("$env:LOCALAPPDATA\AnthropicClaude\claude.exe", 'https://claude.ai')
  'word'         = @('winword')
  'excel'        = @('excel')
}
function Find-App($name) {
  $n = ($name + '').ToLower().Trim() -replace 'visual studio code|vscode|vs-code', 'vs code' -replace 'files|explorer|my files', 'file explorer' -replace 'calc$', 'calculator' -replace 'google chrome', 'chrome' -replace 'microsoft edge', 'edge'
  foreach ($k in $apps.Keys) { if ($n -eq $k -or $n -like "*$k*") { return $k } }
  return $null
}
# ---- screen look: one screenshot, only when the buddy asks. It is shrunk, then encrypted with a key made from
# your pairing code before it leaves the PC, so the relay only ever holds scrambled bytes (and deletes them within hours).
$encKey = $hmac.ComputeHash([Text.Encoding]::UTF8.GetBytes('deskbuddy-enc'))
$macKey = $hmac.ComputeHash([Text.Encoding]::UTF8.GetBytes('deskbuddy-mac'))
function Shot {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  try { [void][DB.Act]::SetProcessDPIAware() } catch { }
  $bd = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object System.Drawing.Bitmap $bd.Width, $bd.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($bd.Location, [System.Drawing.Point]::Empty, $bd.Size); $g.Dispose()
  $w = [math]::Min(1280, $bd.Width); $h = [int]($bd.Height * $w / $bd.Width)
  $sm = New-Object System.Drawing.Bitmap -ArgumentList $bmp, $w, $h; $bmp.Dispose()
  $jpg = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
  $ep = New-Object System.Drawing.Imaging.EncoderParameters 1
  $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality), ([long]70)
  # ntfy.sh takes files up to 2 MB, so lower the quality until it fits
  foreach ($q in 70, 50, 35, 25) {
    $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality), ([long]$q)
    $ms = New-Object System.IO.MemoryStream; $sm.Save($ms, $jpg, $ep)
    if ($ms.Length -lt 1800000) { break }
  }
  $sm.Dispose()
  return , $ms.ToArray()
}
function Seal([byte[]]$data) {
  $aes = [System.Security.Cryptography.Aes]::Create(); $aes.Mode = 'CBC'; $aes.Padding = 'PKCS7'; $aes.Key = $encKey; $aes.GenerateIV()
  $ct = $aes.CreateEncryptor().TransformFinalBlock($data, 0, $data.Length)
  $body = New-Object byte[] (16 + $ct.Length); [Array]::Copy($aes.IV, 0, $body, 0, 16); [Array]::Copy($ct, 0, $body, 16, $ct.Length)
  $mac = (New-Object System.Security.Cryptography.HMACSHA256 (, $macKey)).ComputeHash($body)
  $out = New-Object byte[] ($body.Length + 32); [Array]::Copy($body, 0, $out, 0, $body.Length); [Array]::Copy($mac, 0, $out, $body.Length, 32)
  return , $out
}
# ---- focus: the only apps Jarvis may close. Closing works like clicking X, so an app with unsaved work asks you first.
$distract = [ordered]@{
  'discord' = @('Discord'); 'whatsapp' = @('WhatsApp', 'WhatsApp.Root'); 'telegram' = @('Telegram'); 'steam' = @('steam'); 'epic games' = @('EpicGamesLauncher')
  'instagram' = @('Instagram'); 'tiktok' = @('TikTok'); 'netflix' = @('Netflix'); 'messenger' = @('Messenger'); 'spotify' = @('Spotify')
  'xbox' = @('XboxPcApp'); 'roblox' = @('RobloxPlayerBeta'); 'battle.net' = @('Battle.net'); 'riot' = @('RiotClientServices'); 'slack' = @('slack')
}
function Close-Apps($list) {
  $closed = @(); $notrun = @(); $nope = @()
  foreach ($x in (($list + '') -split ',')) {
    $k = $x.Trim().ToLower(); if (-not $k) { continue }
    if (-not $distract.Contains($k)) { $nope += $k; continue }
    $ps = @(Get-Process -Name $distract[$k] -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 })
    if ($ps.Count) { foreach ($p in $ps) { [void]$p.CloseMainWindow() }; $closed += $k } else { $notrun += $k }
  }
  $r = @(); if ($closed) { $r += 'closed ' + ($closed -join ', ') }; if ($notrun) { $r += 'not open: ' + ($notrun -join ', ') }
  if ($nope) { $r += 'not on the safe list, left alone: ' + ($nope -join ', ') }
  if (-not $r) { return 'nothing to close' }; return ($r -join '; ')
}
# ---- recent VS Code folders (read from VS Code's own recent list; Jarvis only opens folders that are on it)
function Recent {
  $found = New-Object System.Collections.Generic.List[string]
  foreach ($f in @("$env:APPDATA\Code\User\globalStorage\state.vscdb", "$env:APPDATA\Code\User\globalStorage\storage.json")) {
    if (-not (Test-Path $f)) { continue }
    try {
      $fs = [IO.File]::Open($f, 'Open', 'Read', 'ReadWrite'); $rd = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8); $txt = $rd.ReadToEnd(); $rd.Close()
      foreach ($mm in [regex]::Matches($txt, '"folderUri"\s*:\s*"file:///([^"]+)"')) {
        $p = [Uri]::UnescapeDataString($mm.Groups[1].Value) -replace '/', '\'
        if (-not $found.Contains($p) -and (Test-Path -LiteralPath $p)) { $found.Add($p) }
      }
    } catch { }
  }
  return , $found
}
function Run($a, $arg, $n, $confirmed) {
  switch ($a) {
    'ping'   { return "online ($env:COMPUTERNAME)" }
    'open_app' {
      $k = Find-App $arg
      if (-not $k) { return "I can't open '$arg'. I can open: " + (($apps.Keys) -join ', ') }
      if ($k -eq 'discord') { try { Start-Process "$env:LOCALAPPDATA\Discord\Update.exe" -ArgumentList '--processStart Discord.exe'; return 'opened Discord' } catch { return 'Discord is not installed' } }
      if (Open-First $apps[$k]) { return "opened $k" } else { return "$k does not seem to be installed" }
    }
    'open_url' {
      $u = ($arg + '').Trim(); if ($u -notmatch '^https?://') { $u = 'https://' + $u }
      if ($u -notmatch '^https?://[^\s"<>]+$') { return 'that does not look like a website' }
      Start-Process $u; return "opened $u"
    }
    'search' { Start-Process ('https://www.google.com/search?q=' + [uri]::EscapeDataString($arg)); return "searched for $arg" }
    'youtube' { Start-Process ('https://www.youtube.com/results?search_query=' + [uri]::EscapeDataString($arg)); return "searched YouTube for $arg" }
    'coding_setup' {
      $ok = Open-First $apps['vs code']
      Start-Process 'https://github.com'; Start-Process 'https://claude.ai'
      return ($(if ($ok) { 'opened VS Code, GitHub and Claude' } else { 'opened GitHub and Claude (VS Code not found)' }))
    }
    'play_pause' { Key 0xB3; return 'play/pause' }
    'next_track' { Key 0xB0; return 'next track' }
    'previous_track' { Key 0xB1; return 'previous track' }
    'volume_up' { Key 0xAF ([math]::Max(1, [math]::Min(25, $n))); return 'volume up' }
    'volume_down' { Key 0xAE ([math]::Max(1, [math]::Min(25, $n))); return 'volume down' }
    'mute' { Key 0xAD; return 'mute toggled' }
    'show_desktop' { (New-Object -ComObject Shell.Application).ToggleDesktop(); return 'showing the desktop' }
    'lock' { Start-Process rundll32.exe 'user32.dll,LockWorkStation'; return 'locked the PC' }
    'sleep' { if (-not $confirmed) { return 'needs a yes first' }; Add-Type -AssemblyName System.Windows.Forms; Start-Job { Start-Sleep 3; [System.Windows.Forms.Application]::SetSuspendState('Suspend', $false, $false) } | Out-Null; return 'going to sleep in 3 seconds' }
    'shutdown' { if (-not $confirmed) { return 'needs a yes first' }; shutdown.exe /s /t 60 /c "Desk Buddy: shutting down in 60 seconds"; return 'shutting down in 60 seconds (say cancel shutdown to stop it)' }
    'restart' { if (-not $confirmed) { return 'needs a yes first' }; shutdown.exe /r /t 60 /c "Desk Buddy: restarting in 60 seconds"; return 'restarting in 60 seconds (say cancel shutdown to stop it)' }
    'activity' { return (Activity) }
    'close_apps' { if (-not $confirmed) { return 'needs a yes first' }; return (Close-Apps $arg) }
    'recent_projects' {
      $r = Recent; if (-not $r.Count) { return 'no recent VS Code folders found' }
      return 'recent folders, newest first: ' + (($r | Select-Object -First 8 | ForEach-Object { Split-Path $_ -Leaf }) -join ', ')
    }
    'open_project' {
      $r = Recent; $q = ($arg + '').Trim().ToLower(); if (-not $q) { return 'which project?' }
      $hit = $r | Where-Object { (Split-Path $_ -Leaf).ToLower() -eq $q } | Select-Object -First 1
      if (-not $hit) { $hit = $r | Where-Object { (Split-Path $_ -Leaf).ToLower() -like "*$q*" } | Select-Object -First 1 }
      if (-not $hit) { return "no recent folder called '$arg'" }
      foreach ($e in @("$env:LOCALAPPDATA\Programs\Microsoft VS Code\Code.exe", "$env:ProgramFiles\Microsoft VS Code\Code.exe")) { if (Test-Path $e) { Start-Process $e -ArgumentList ('"' + $hit + '"'); return "opened $(Split-Path $hit -Leaf) in VS Code" } }
      try { Start-Process 'code' -ArgumentList ('"' + $hit + '"') -ErrorAction Stop; return "opened $(Split-Path $hit -Leaf) in VS Code" } catch { return 'VS Code not found' }
    }
    'cancel_shutdown' { shutdown.exe /a 2>$null; return 'cancelled' }
    default { return "unknown action $a" }
  }
}
function ReplyFile($id, [byte[]]$bytes, $msg) {
  $h = @{ 'X-Message' = (@{ id = $id; ok = $true; msg = $msg; file = 1 } | ConvertTo-Json -Compress); 'X-Filename' = 's.bin' }
  Invoke-RestMethod -Method Put -Uri "https://ntfy.sh/$topic-r" -Body $bytes -Headers $h -ContentType 'application/octet-stream' | Out-Null
}
function Reply($id, $ok, $msg) {
  try { Invoke-RestMethod -Method Post -Uri "https://ntfy.sh/$topic-r" -Body (@{ id = $id; ok = $ok; msg = $msg } | ConvertTo-Json -Compress) -ContentType 'text/plain' | Out-Null } catch { Say "reply failed: $($_.Exception.Message)" 'Yellow' }
}

# ---- listen ----
$seen = New-Object 'System.Collections.Generic.HashSet[string]'
Say 'Listening for your buddy...' 'Green'
while ($true) {
  try {
    $req = [System.Net.HttpWebRequest]::Create("https://ntfy.sh/$topic/json")
    $req.Timeout = 30000; $req.ReadWriteTimeout = 100000
    $resp = $req.GetResponse()
    $rd = New-Object System.IO.StreamReader($resp.GetResponseStream())
    while (($line = $rd.ReadLine()) -ne $null) {
      if (-not $line) { continue }
      $ev = $line | ConvertFrom-Json
      if ($ev.event -ne 'message') { continue }
      try { $m = $ev.message | ConvertFrom-Json } catch { continue }
      $conf = [bool]$m.c
      $payload = "$($m.id)|$($m.a)|$($m.arg)|$($m.n)|$($m.t)|$([int]$conf)"
      if ((Sign $payload) -ne $m.sig) { Say 'ignored a message with a wrong signature' 'Yellow'; continue }
      $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
      if ([math]::Abs($now - [double]$m.t) -gt 120000) { Say 'ignored an old message' 'Yellow'; continue }
      if (-not $seen.Add([string]$m.id)) { continue }
      if ($m.a -eq 'screenshot') {
        try { ReplyFile $m.id (Seal (Shot)) 'screenshot'; Say 'Took ONE screenshot and sent it to your phone (encrypted).' 'Magenta' }
        catch { Say "screenshot failed: $($_.Exception.Message)" 'Yellow'; Reply $m.id $false "screenshot failed: $($_.Exception.Message)" }
        continue
      }
      $out = ''
      try { $out = Run $m.a $m.arg ([int]$m.n) $conf } catch { $out = "failed: $($_.Exception.Message)" }
      Say "$($m.a) $($m.arg) -> $out" 'Cyan'
      Reply $m.id $true $out
    }
  } catch {
    Say "connection dropped, retrying... ($($_.Exception.Message))" 'DarkGray'
    Start-Sleep -Seconds 5
  }
}
