# Desk Buddy - Jarvis PC helper
# Lets your desk buddy open apps, websites and recent VS Code folders, start your coding setup, control media/volume (including an exact level),
# lock this PC, and close distraction apps from a fixed list.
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
Add-Type -Namespace DB -Name Keys -MemberDefinition @'
[DllImport("user32.dll")] public static extern void keybd_event(byte b, byte s, uint f, UIntPtr e);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
[DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
[DllImport("user32.dll")] public static extern void SwitchToThisWindow(IntPtr h, bool alt);
[DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
'@
# Which coding apps are open (process names only, nothing else)
function Activity {
  $names = @('Code', 'Cursor', 'devenv', 'idea64', 'pycharm64', 'WindowsTerminal')
  $open = @(Get-Process -Name $names -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName -Unique)
  return "coding=" + ($open -join ',')
}
function Key([byte]$vk, [int]$n = 1) { for ($i = 0; $i -lt $n; $i++) { [DB.Keys]::keybd_event($vk, 0, 0, [UIntPtr]::Zero); [DB.Keys]::keybd_event($vk, 0, 2, [UIntPtr]::Zero); Start-Sleep -Milliseconds 30 } }
# Browser tabs: bring the browser window to the front, then press its normal keyboard shortcut (like Ctrl+W).
function Combo([byte[]]$keys) {
  foreach ($k in $keys) { [DB.Keys]::keybd_event($k, 0, 0, [UIntPtr]::Zero) }
  Start-Sleep -Milliseconds 40
  for ($i = $keys.Length - 1; $i -ge 0; $i--) { [DB.Keys]::keybd_event($keys[$i], 0, 2, [UIntPtr]::Zero) }
}
function Front-Is($names) {
  $fp = [uint32]0; [void][DB.Keys]::GetWindowThreadProcessId([DB.Keys]::GetForegroundWindow(), [ref]$fp)
  if (-not $fp) { return $false }
  try { return ($names -contains (Get-Process -Id $fp -ErrorAction Stop).ProcessName.ToLower()) } catch { return $false }
}
function Focus-Win($br, $names) {
  if (-not (Front-Is $names)) {
  $h = $br.MainWindowHandle
  if ([DB.Keys]::IsIconic($h)) { [void][DB.Keys]::ShowWindow($h, 9) }   # 9 = restore from minimised
  # Windows only lets the app you last used take the front, so tap Alt first (the usual trick), then ask
  [DB.Keys]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [DB.Keys]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
  [void][DB.Keys]::SetForegroundWindow($h)
  Start-Sleep -Milliseconds 300
  if (-not (Front-Is $names)) { [void](New-Object -ComObject WScript.Shell).AppActivate($br.Id); Start-Sleep -Milliseconds 300 }
  if (-not (Front-Is $names)) {
    # borrow the current front window's input queue for a moment, which Windows allows to hand over the front
    $fp = [uint32]0; $ft = [DB.Keys]::GetWindowThreadProcessId([DB.Keys]::GetForegroundWindow(), [ref]$fp); $me = [DB.Keys]::GetCurrentThreadId()
    [void][DB.Keys]::AttachThreadInput($me, $ft, $true)
    [void][DB.Keys]::BringWindowToTop($h); [void][DB.Keys]::SetForegroundWindow($h)
    [void][DB.Keys]::AttachThreadInput($me, $ft, $false)
    Start-Sleep -Milliseconds 300
  }
  if (-not (Front-Is $names)) { [DB.Keys]::SwitchToThisWindow($h, $true); Start-Sleep -Milliseconds 400 }
}
  return (Front-Is $names)
}
function Tab-Do($what) {
  $map = @{ 'close' = @(0x11, 0x57); 'new' = @(0x11, 0x54); 'reopen' = @(0x11, 0x10, 0x54); 'next' = @(0x11, 0x09); 'previous' = @(0x11, 0x10, 0x09) }
  $w = ($what + '').Trim().ToLower() -replace '^prev$', 'previous' -replace '^open$', 'new' -replace 'restore', 'reopen'
  if (-not $map.ContainsKey($w)) { return 'I can do: close, new, next, previous, reopen' }
  $names = @('chrome', 'msedge', 'firefox', 'brave', 'opera')
  $br = Get-Process -Name $names -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if (-not $br) { return 'no browser window is open' }
  [void](Focus-Win $br $names)
  # only press keys if a browser is really in front, so nothing else gets closed by accident
  if (-not (Front-Is $names)) { return "couldn't bring $($br.ProcessName) to the front, so I didn't press anything" }
  Combo ([byte[]]$map[$w])
  $done = @{ 'close' = 'closed the tab'; 'new' = 'opened a new tab'; 'reopen' = 'reopened the last closed tab'; 'next' = 'switched to the next tab'; 'previous' = 'switched to the previous tab' }
  return "$($done[$w]) in $($br.ProcessName)"
}
# Media: uses Windows' own "now playing" controls (the same ones as the volume pop-up), so it can see the title of
# what each app or browser tab is playing and play/pause that one. Nothing else is read.
function Await($op, [Type]$t) {
  Add-Type -AssemblyName System.Runtime.WindowsRuntime
  $m = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } | Select-Object -First 1
  $task = $m.MakeGenericMethod($t).Invoke($null, @($op))
  if (-not $task.Wait(4000)) { throw 'Windows media controls did not answer' }
  return $task.Result
}
function Media-Sessions {
  [void][Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
  $mgr = Await ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]::RequestAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager])
  $out = @()
  foreach ($x in $mgr.GetSessions()) {
    $p = $null; try { $p = Await ($x.TryGetMediaPropertiesAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties]) } catch { }
    $app = ($x.SourceAppUserModelId -split '[\\!]')[-1] -replace '\.exe$', ''
    $st = "$($x.GetPlaybackInfo().PlaybackStatus)".ToLower()
    $out += [pscustomobject]@{ S = $x; App = $app; Title = "$($p.Title)"; Artist = "$($p.Artist)"; State = $st }
  }
  return , $out
}
function Media-Do($what, $words) {
  $all = Media-Sessions
  if (-not $all.Count) { return 'nothing is playing or paused on the PC right now' }
  if ($what -eq 'list') { return 'media on the PC: ' + (($all | ForEach-Object { "$($_.Title)$(if ($_.Artist) { ' - ' + $_.Artist }) in $($_.App) ($($_.State))" }) -join '; ') }
  $q = ($words + '').Trim().ToLower()
  $hit = $null
  if ($q) {
    $hit = $all | Where-Object { "$($_.Title) $($_.Artist)".ToLower().Contains($q) } | Select-Object -First 1
    if (-not $hit) { $ws = $q -split '\s+' | Where-Object { $_.Length -gt 2 }; $hit = $all | Sort-Object { $t = "$($_.Title) $($_.Artist)".ToLower(); -(@($ws | Where-Object { $t.Contains($_) }).Count) } | Where-Object { $t = "$($_.Title) $($_.Artist)".ToLower(); @($ws | Where-Object { $t.Contains($_) }).Count -gt 0 } | Select-Object -First 1 }
    if (-not $hit) { return "nothing open matches '$words'. Open: " + (($all | ForEach-Object { $_.Title }) -join '; ') }
  } else {
    $hit = $all | Where-Object { $_.State -eq $(if ($what -eq 'play') { 'paused' } else { 'playing' }) } | Select-Object -First 1
    if (-not $hit) { $hit = $all[0] }
  }
  if ($what -eq 'play') { [void](Await ($hit.S.TryPlayAsync()) ([bool])); return "playing $($hit.Title) in $($hit.App)" }
  [void](Await ($hit.S.TryPauseAsync()) ([bool])); return "paused $($hit.Title) in $($hit.App)"
}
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
# Any other app: look it up in the Start menu by name (the same list you see when you press the Windows key) and open it from there.
function Find-StartApp($name) {
  $n = ($name + '').ToLower().Trim(); if ($n.Length -lt 2) { return $null }
  $all = @(); try { $all = @(Get-StartApps | Where-Object { $_.Name -notmatch 'uninstall|readme|release notes|documentation' }) } catch { }
  $hit = $all | Where-Object { $_.Name.ToLower() -eq $n } | Select-Object -First 1
  if (-not $hit) { $hit = $all | Where-Object { $_.Name.ToLower() -like "$n*" } | Sort-Object { $_.Name.Length } | Select-Object -First 1 }
  if (-not $hit) { $hit = $all | Where-Object { $_.Name.ToLower() -like "*$n*" } | Sort-Object { $_.Name.Length } | Select-Object -First 1 }
  if ($hit) { return @{ name = $hit.Name; target = "shell:AppsFolder\$($hit.AppID)" } }
  $dirs = @("$env:APPDATA\Microsoft\Windows\Start Menu\Programs", "$env:ProgramData\Microsoft\Windows\Start Menu\Programs")
  $lnks = @(foreach ($d in $dirs) { if (Test-Path $d) { Get-ChildItem $d -Recurse -Filter *.lnk -ErrorAction SilentlyContinue } }) | Where-Object { $_.BaseName -notmatch 'uninstall|readme' }
  $l = $lnks | Where-Object { $_.BaseName.ToLower() -like "*$n*" } | Sort-Object { $_.BaseName.Length } | Select-Object -First 1
  if ($l) { return @{ name = $l.BaseName; target = $l.FullName } }
  return $null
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
# Shut down / restart after a 60 second warning box on the PC screen (press Cancel there to stop it).
# Windows' own "shutdown /t 60" force-closes apps when the time is up, which would lose unsaved work, so instead we wait
# here and then ask Windows normally (/t 0): any app with unsaved work gets to ask you first.
function Power-Later($flag, $word) {
  Get-Job -Name 'deskbuddy-power' -ErrorAction SilentlyContinue | Stop-Job -PassThru | Remove-Job -Force
  Start-Job -Name 'deskbuddy-power' -ArgumentList $flag, $word {
    param($f, $w)
    $r = -1
    try { $r = (New-Object -ComObject WScript.Shell).Popup("Desk Buddy: $w in 60 seconds.`n`nPress Cancel to stop it. Apps with unsaved work will still ask you first.", 60, 'Desk Buddy', 1 + 48) } catch { Start-Sleep 60 }
    if ($r -ne 2) { shutdown.exe "/$f" /t 0 }
  } | Out-Null
  return "$word in 60 seconds (a box on the PC can cancel it, or say cancel shutdown). Unsaved work won't be force-closed."
}
function Run($a, $arg, $n, $confirmed) {
  switch ($a) {
    'ping'   { return "online ($env:COMPUTERNAME)" }
    'open_app' {
      $k = Find-App $arg
      if (-not $k) {
        $f = Find-StartApp $arg
        if ($f) { try { Start-Process $f.target -ErrorAction Stop; return "opened $($f.name)" } catch { return "found $($f.name) but Windows would not open it" } }
        return "I couldn't find an app called '$arg' in the Start menu"
      }
      if ($k -eq 'discord') { try { Start-Process "$env:LOCALAPPDATA\Discord\Update.exe" -ArgumentList '--processStart Discord.exe'; return 'opened Discord' } catch { return 'Discord is not installed' } }
      if (Open-First $apps[$k]) { return "opened $k" } else { return "$k does not seem to be installed" }
    }
    'open_url' {
      $u = ($arg + '').Trim(); if ($u -notmatch '^https?://') { $u = 'https://' + $u }
      if ($u -notmatch '^https?://[^\s"<>]+$') { return 'that does not look like a website' }
      Start-Process $u; return "opened $u"
    }
    'search' { Start-Process ('https://www.google.com/search?q=' + [uri]::EscapeDataString($arg)); return "searched for $arg" }
    'youtube_play' {
      # Reads YouTube's normal search page (like a browser would), takes the first video, and opens it.
      $q = ($arg + '').Trim(); if (-not $q) { return 'what should I play?' }
      $u = 'https://www.youtube.com/results?sp=EgIQAQ%253D%253D&search_query=' + [uri]::EscapeDataString($q)
      try {
        $wc = New-Object System.Net.WebClient; $wc.Encoding = [Text.Encoding]::UTF8
        $wc.Headers.Add('User-Agent', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'); $wc.Headers.Add('Accept-Language', 'en-US,en;q=0.9')
        $html = $wc.DownloadString($u); $wc.Dispose()
        $mm = [regex]::Match($html, '"videoRenderer":\{"videoId":"([A-Za-z0-9_-]{11})"')
        if (-not $mm.Success) { $mm = [regex]::Match($html, '"videoId":"([A-Za-z0-9_-]{11})"') }
        if ($mm.Success) {
          $tm = [regex]::Match($html.Substring($mm.Index), '"title":\{"runs":\[\{"text":"((?:[^"\\]|\\.)*)"')
          Start-Process ('https://www.youtube.com/watch?v=' + $mm.Groups[1].Value)
          if ($tm.Success) { return 'playing: ' + ($tm.Groups[1].Value -replace '\\u0026', '&' -replace '\\"', '"') } else { return 'playing the first result' }
        }
      } catch { }
      Start-Process $u; return 'could not pick a video, so I opened the search results instead'
    }
    'youtube' { Start-Process ('https://www.youtube.com/results?search_query=' + [uri]::EscapeDataString($arg)); return "searched YouTube for $arg" }
    'coding_setup' {
      $ok = Open-First $apps['vs code']
      Start-Process 'https://github.com'; Start-Process 'https://claude.ai'
      return ($(if ($ok) { 'opened VS Code, GitHub and Claude' } else { 'opened GitHub and Claude (VS Code not found)' }))
    }
    'browser_tab' { return (Tab-Do $arg) }
    'claude_paste' {
      # Copies Lila's request to the clipboard, brings the Claude desktop app to the front and pastes it (Ctrl+V).
      # It does NOT press Enter: you read it and send it yourself.
      $t = ($arg + '').Trim(); if (-not $t) { return 'nothing to paste' }
      Set-Clipboard -Value $t
      $names = @('claude')
      $w = Get-Process -Name $names -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
      if (-not $w) {
        $f = Find-StartApp 'claude'
        if (-not $f) { Start-Process ('https://claude.ai/new?q=' + [uri]::EscapeDataString($t)); return 'the Claude desktop app is not installed, so I opened Claude in the browser with the request filled in (not sent yet)' }
        Start-Process $f.target
        for ($i = 0; $i -lt 30 -and -not $w; $i++) { Start-Sleep -Milliseconds 500; $w = Get-Process -Name $names -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1 }
        Start-Sleep -Seconds 3
      }
      if (-not $w) { return 'opened the Claude app, but its window did not show up in time. The request is copied: click the message box and press Ctrl+V' }
      if (-not (Focus-Win $w $names)) { return "couldn't bring Claude to the front, so I didn't paste. The request is copied: click Claude's message box and press Ctrl+V" }
      Start-Sleep -Milliseconds 500
      Combo ([byte[]]@(0x11, 0x56))
      return 'pasted the request into the Claude app (not sent: check it went into a new chat, then press Enter)'
    }
    'media_list' { return (Media-Do 'list' '') }
    'media_play' { return (Media-Do 'play' $arg) }
    'media_pause' { return (Media-Do 'pause' $arg) }
    'play_pause' { Key 0xB3; return 'play/pause' }
    'next_track' { Key 0xB0; return 'next track' }
    'previous_track' { Key 0xB1; return 'previous track' }
    'volume_up' { Key 0xAF ([math]::Max(1, [math]::Min(25, $n))); return 'volume up' }
    'volume_down' { Key 0xAE ([math]::Max(1, [math]::Min(25, $n))); return 'volume down' }
    'mute' { Key 0xAD; return 'mute toggled' }
    'set_volume' {
      # Presses the normal volume keys: all the way down, then up in 2% steps (you'll see the usual volume pop-up).
      $p = 0; if (-not [int]::TryParse(($arg + '').Trim().TrimEnd('%'), [ref]$p)) { return 'what volume? say a number from 0 to 100' }
      $p = [math]::Max(0, [math]::Min(100, $p)); Key 0xAE 50; $up = [math]::Round($p / 2); if ($up -gt 0) { Key 0xAF $up }
      return "volume set to $($up * 2)%"
    }
    'show_desktop' { (New-Object -ComObject Shell.Application).ToggleDesktop(); return 'showing the desktop' }
    'lock' { Start-Process rundll32.exe 'user32.dll,LockWorkStation'; return 'locked the PC' }
    'sleep' { if (-not $confirmed) { return 'needs a yes first' }; Add-Type -AssemblyName System.Windows.Forms; Start-Job { Start-Sleep 3; [System.Windows.Forms.Application]::SetSuspendState('Suspend', $false, $false) } | Out-Null; return 'going to sleep in 3 seconds' }
    'shutdown' { if (-not $confirmed) { return 'needs a yes first' }; return (Power-Later 's' 'shutting down') }
    'restart' { if (-not $confirmed) { return 'needs a yes first' }; return (Power-Later 'r' 'restarting') }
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
    'cancel_shutdown' { Get-Job -Name 'deskbuddy-power' -ErrorAction SilentlyContinue | Stop-Job -PassThru | Remove-Job -Force; shutdown.exe /a 2>$null; return 'cancelled' }
    default { return "unknown action $a" }
  }
}
function Ack($id) {
  try { Invoke-RestMethod -Method Post -Uri "https://ntfy.sh/$topic-r" -Body (@{ id = $id; ack = 1 } | ConvertTo-Json -Compress) -ContentType 'text/plain' | Out-Null } catch { }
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
      # slow jobs: tell the phone straight away that the command arrived
      if ($m.a -in @('media_list', 'media_play', 'media_pause', 'youtube_play', 'recent_projects', 'open_project', 'close_apps', 'coding_setup')) { Ack $m.id }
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
