#requires -Version 5.1
param(
    [string]$GamePath = (Join-Path $PSScriptRoot '..\..\..'),
    [string]$LogPath = (Join-Path $env:USERPROFILE 'AppData\LocalLow\JoppieToppie\Galaxy on Fire 2\Player.log'),
    [switch]$Tray
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-ImportText([string]$Chinese, [string]$English) {
    if ((Get-UICulture).Name.StartsWith('zh', [StringComparison]::OrdinalIgnoreCase)) { return $Chinese }
    return $English
}

function Test-AudioFile([IO.FileInfo]$File) {
    return $File.Extension -in '.ogg', '.mp3', '.wav' -and $File.Length -gt 0 -and
        -not ($File.Attributes -band [IO.FileAttributes]::ReparsePoint)
}

function Get-LibraryFiles([IO.DirectoryInfo]$Root) {
    if ($Root.Attributes -band [IO.FileAttributes]::ReparsePoint) { return }
    $pending = New-Object 'System.Collections.Generic.Stack[System.IO.DirectoryInfo]'
    $pending.Push($Root)
    while ($pending.Count -gt 0) {
        $folder = $pending.Pop()
        foreach ($child in $folder.GetDirectories()) {
            if (-not ($child.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $pending.Push($child) }
        }
        foreach ($file in $folder.GetFiles()) {
            if (Test-AudioFile $file) { $file }
        }
    }
}

function Get-SafeDirectory([string]$Parent, [string]$Relative) {
    $directory = $Parent
    foreach ($part in ($Relative -split '[\\/]')) {
        if ($part -eq '') { continue }
        if ($part -in '.', '..' -or $part.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) {
            throw 'Invalid library path.'
        }
        $directory = Join-Path $directory $part
        if (-not [IO.Directory]::Exists($directory)) { [void][IO.Directory]::CreateDirectory($directory) }
        if ([IO.File]::GetAttributes($directory) -band [IO.FileAttributes]::ReparsePoint) {
            throw 'The library destination contains a junction or symbolic link.'
        }
    }
    return $directory
}

function Add-AudioFile([IO.FileInfo]$Source, [string]$Destination) {
    $target = Join-Path $Destination $Source.Name
    $index = 1
    $sourceHash = $null
    while ([IO.File]::Exists($target) -or [IO.Directory]::Exists($target)) {
        if ([IO.File]::Exists($target)) {
            $existing = [IO.FileInfo]::new($target)
            if ($existing.Length -eq $Source.Length -and -not ($existing.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                if (-not $sourceHash) { $sourceHash = (Get-FileHash -LiteralPath $Source.FullName).Hash }
                if ((Get-FileHash -LiteralPath $target).Hash -eq $sourceHash) { return $false }
            }
        }
        $index++
        $stem = [IO.Path]::GetFileNameWithoutExtension($Source.Name)
        $target = Join-Path $Destination ("{0} ({1}){2}" -f $stem, $index, $Source.Extension)
    }
    $temporary = Join-Path $Destination ('.gof2-import-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::Copy($Source.FullName, $temporary)
        [IO.File]::Move($temporary, $target)
    }
    finally {
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
    return $true
}

function Show-ImportDialog([string]$Kind) {
    $owner = New-Object Windows.Forms.Form
    $owner.ShowInTaskbar = $false
    $owner.TopMost = $true
    $owner.Opacity = 0
    $owner.Show()
    $owner.Activate()
    try {
        if ($Kind -in 'folder', 'register') {
            $dialog = New-Object Windows.Forms.FolderBrowserDialog
            $dialog.Description = if ($Kind -eq 'register') {
                Get-ImportText '选择要在星际点唱机中播放的曲库文件夹。歌曲保留在原文件夹。' 'Choose a music folder to play in the jukebox. Songs stay in the selected folder.'
            }
            else { Get-ImportText '选择曲库文件夹。支持的歌曲和子文件夹将复制到星际点唱机。' 'Select a music folder. Its audio files and subfolders will be copied.' }
            $dialog.ShowNewFolderButton = $false
            try {
                if ($dialog.ShowDialog($owner) -eq [Windows.Forms.DialogResult]::OK) {
                    $root = [IO.DirectoryInfo]::new($dialog.SelectedPath)
                    if ($Kind -eq 'register') { return @{ Root = $root } }
                    return @{ Root = $root; Files = @(Get-LibraryFiles $root) }
                }
            }
            finally { $dialog.Dispose() }
        }
        else {
            $dialog = New-Object Windows.Forms.OpenFileDialog
            $dialog.Title = Get-ImportText '选择歌曲 · 星际点唱机' 'Select songs for GoF2 Re Jukebox'
            $dialog.Filter = 'Audio (*.ogg;*.mp3;*.wav)|*.ogg;*.mp3;*.wav'
            $dialog.Multiselect = $true
            $dialog.InitialDirectory = [Environment]::GetFolderPath([Environment+SpecialFolder]::MyMusic)
            try {
                if ($dialog.ShowDialog($owner) -eq [Windows.Forms.DialogResult]::OK) {
                    return @{ Root = $null; Files = @(foreach ($file in $dialog.FileNames) { [IO.FileInfo]::new($file) }) }
                }
            }
            finally { $dialog.Dispose() }
        }
    }
    finally { $owner.Dispose() }
}

function Import-Selection($Selection, [string]$Tracks) {
    $imported = 0
    $failed = 0
    foreach ($file in $Selection.Files) {
        if (-not (Test-AudioFile $file)) { continue }
        try {
            $relative = ''
            if ($Selection.Root) {
                $relative = $Selection.Root.Name.TrimEnd('\', '/')
                # On a drive root, use the drive letter as the library name.
                if ($relative.EndsWith(':')) { $relative = $relative.TrimEnd(':') }
                $subfolder = $file.DirectoryName.Substring($Selection.Root.FullName.TrimEnd('\', '/').Length).TrimStart('\', '/')
                if ($subfolder) { $relative = Join-Path $relative $subfolder }
            }
            $destination = Get-SafeDirectory $Tracks $relative
            if (Add-AudioFile $file $destination) { $imported++ }
        }
        catch {
            $failed++
            Write-Warning ("Could not import {0}. {1}" -f $file.Name, $_.Exception.Message)
        }
    }
    return @{ Count = $imported; Failed = $failed }
}

function Write-Receipt([string]$Receipt, [string]$RequestId, [string]$Status, [int]$Count) {
    $temporary = $Receipt + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    try {
        [IO.File]::WriteAllText($temporary, "$RequestId`n$Status`n$Count`n", [Text.UTF8Encoding]::new($false))
        for ($attempt = 0; $attempt -lt 8; $attempt++) {
            try {
                if ([IO.File]::Exists($Receipt)) {
                    [IO.File]::Replace($temporary, $Receipt, [System.Management.Automation.Language.NullString]::Value)
                }
                else { [IO.File]::Move($temporary, $Receipt) }
                return
            }
            catch [IO.IOException] {
                if ($attempt -eq 7) { throw }
                Start-Sleep -Milliseconds 75
            }
        }
    }
    finally {
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
}

function Read-Requests([string]$Path, $Cursor) {
    if (-not [IO.File]::Exists($Path)) {
        if ($Cursor.Created) { $Cursor.Created = $null; $Cursor.Offset = 0; $Cursor.Partial = '' }
        return
    }
    $file = [IO.FileInfo]::new($Path)
    $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
    try { $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, $share) }
    catch [IO.IOException] { return }
    try {
        $length = $stream.Length
        if ($Cursor.SkipExisting) {
            $Cursor.SkipExisting = $false
            $Cursor.Created = $file.CreationTimeUtc
            $Cursor.Offset = $length
            return
        }
        if ($file.CreationTimeUtc -ne $Cursor.Created -or $length -lt $Cursor.Offset) {
            $Cursor.Created = $file.CreationTimeUtc
            $Cursor.Offset = 0
            $Cursor.Partial = ''
        }
        $stream.Position = $Cursor.Offset
        $bytes = New-Object 'byte[]' 65536
        while ($stream.Position -lt $length) {
            $count = $stream.Read($bytes, 0, [int][Math]::Min($bytes.Length, $length - $stream.Position))
            if ($count -eq 0) { break }
            $lines = ($Cursor.Partial + [Text.Encoding]::ASCII.GetString($bytes, 0, $count)).Split("`n")
            $Cursor.Partial = $lines[-1]
            if ($Cursor.Partial.Length -gt 512) { $Cursor.Partial = ' ' }
            for ($i = 0; $i -lt $lines.Count - 1; $i++) {
                $line = $lines[$i].TrimEnd("`r")
                if ($line -cmatch '^Mod script gof2_kaamo_music: \[GoF2MusicImport\] ([A-Za-z0-9_-]{1,80}) (files|folder|register|refresh)$') {
                    @{ Id = $Matches[1]; Kind = $Matches[2]; Track = $null }
                }
                elseif ($line -cmatch '^Mod script gof2_kaamo_music: \[GoF2MusicImport\] ([A-Za-z0-9_-]{1,80}) remove ([0-9a-f]{32})$') {
                    @{ Id = $Matches[1]; Kind = 'remove'; Track = $Matches[2] }
                }
                elseif ($line -cmatch '^Mod script gof2_kaamo_music: \[GoF2MusicPlayback\] ([A-Za-z0-9_-]{1,80}) play ([0-9a-f]{32}) (0(?:\.\d{1,4})?|1(?:\.0{1,4})?)$') {
                    @{ Id = $Matches[1]; Kind = 'play'; Track = $Matches[2]; Volume = [double]::Parse($Matches[3], [Globalization.CultureInfo]::InvariantCulture) }
                }
                elseif ($line -cmatch '^Mod script gof2_kaamo_music: \[GoF2MusicPlayback\] ([A-Za-z0-9_-]{1,80}) sync ([01]) (0(?:\.\d{1,4})?|1(?:\.0{1,4})?)$') {
                    @{ Id = $Matches[1]; Kind = 'sync'; Paused = $Matches[2] -eq '1'; Volume = [double]::Parse($Matches[3], [Globalization.CultureInfo]::InvariantCulture) }
                }
                elseif ($line -cmatch '^Mod script gof2_kaamo_music: \[GoF2MusicPlayback\] ([A-Za-z0-9_-]{1,80}) stop$') {
                    @{ Id = $Matches[1]; Kind = 'stop' }
                }
            }
        }
        $Cursor.Offset = $stream.Position
    }
    finally { $stream.Dispose() }
}

if ($MyInvocation.InvocationName -eq '.') { return }

. (Join-Path $PSScriptRoot 'External-Library.ps1')
. (Join-Path $PSScriptRoot 'External-Player.ps1')

$mod = [IO.Path]::GetFullPath((Join-Path $GamePath 'Mods\gof2_kaamo_music'))
$metadataPath = Join-Path $mod 'mod.json'
if (-not (Test-Path -LiteralPath $metadataPath -PathType Leaf)) { throw 'Install the folder version of the GoF2 Re Jukebox first.' }
$metadata = Get-Content -LiteralPath $metadataPath -Raw -Encoding UTF8 | ConvertFrom-Json
if ($metadata.id -cne 'gof2_kaamo_music' -or ([IO.File]::GetAttributes($mod) -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'The expected GoF2 Re Jukebox folder mod could not be verified.'
}
$tracks = Get-SafeDirectory $mod 'tracks'
$inbox = Get-SafeDirectory $mod 'import'
$receipt = Join-Path $inbox 'receipt.txt'
$playbackReceipt = Join-Path $inbox 'playback.txt'
$cursor = @{ Created = $null; Offset = 0; Partial = ''; SkipExisting = [IO.File]::Exists($LogPath) }
$handled = New-Object 'System.Collections.Generic.HashSet[string]'
$mutex = [Threading.Mutex]::new($false, 'Local\GoF2ReMusicImportHelper')
$locked = $false
$trayIcon = $null
$menu = $null
$script:quit = $false
$playback = $null
$clock = [Diagnostics.Stopwatch]::StartNew()
try {
    try { $locked = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
    if (-not $locked) { throw 'The GoF2 Re music import helper is already open.' }
    $library = Initialize-ExternalLibrary $mod
    Add-Type -AssemblyName System.Windows.Forms
    [Windows.Forms.Application]::EnableVisualStyles()
    if ($Tray) {
        Add-Type -AssemblyName System.Drawing
        $menu = New-Object Windows.Forms.ContextMenuStrip
        $exit = $menu.Items.Add((Get-ImportText '退出导入助手' 'Exit import helper'))
        $exit.Add_Click({ $script:quit = $true })
        $trayIcon = New-Object Windows.Forms.NotifyIcon
        $trayIcon.Icon = [Drawing.SystemIcons]::Application
        $trayIcon.Text = Get-ImportText '星际点唱机导入助手' 'GoF2 Re music import helper'
        $trayIcon.ContextMenuStrip = $menu
        $trayIcon.Visible = $true
    }
    else {
        Write-Host (Get-ImportText '星际点唱机导入助手已就绪。保持此窗口打开，在游戏内点击「添加歌曲」或「登记曲库」。按 Ctrl+C 退出。' 'GoF2 Re Jukebox music import is ready. Leave this window open, then choose Add Songs or Register Library in the game. Ctrl+C exits.')
    }
    while (-not $script:quit) {
        foreach ($request in @(Read-Requests $LogPath $cursor)) {
            if ($request.Kind -eq 'sync') {
                if ($playback -and $request.Id -ceq $playback.Id) {
                    $playback.LastSync = $clock.Elapsed.TotalSeconds
                    Set-AuxTrackPaused $request.Paused
                    Set-AuxTrackVolume $request.Volume
                }
                continue
            }
            if ($request.Kind -eq 'stop') {
                Stop-AuxTrack
                $playback = $null
                Write-Receipt $playbackReceipt $request.Id 'idle' 0
                continue
            }
            if (-not $handled.Add($request.Id)) { continue }
            if ($request.Kind -eq 'play') {
                $file = Find-ExternalTrack $library $request.Track
                if ($file) {
                    Start-AuxTrack $file $request.Volume
                    $playback = @{ Id = $request.Id; Track = $request.Track; LastSync = $clock.Elapsed.TotalSeconds; Status = 'opening' }
                    Write-Receipt $playbackReceipt $request.Id 'opening' 0
                }
                else {
                    Stop-AuxTrack
                    $playback = $null
                    Write-Receipt $playbackReceipt $request.Id 'error' 0
                }
                continue
            }
            $count = 0
            $status = 'cancel'
            try {
                if ($request.Kind -eq 'remove') {
                    $status = if (Remove-ExternalLibrary $library $request.Track) { 'ok' } else { 'error' }
                    if ($playback -and -not (Find-ExternalTrack $library $playback.Track)) {
                        Stop-AuxTrack
                        Write-Receipt $playbackReceipt $playback.Id 'idle' 0
                        $playback = $null
                    }
                }
                elseif ($request.Kind -eq 'refresh') {
                    Update-ExternalLibrary $library
                    if ($playback -and -not (Find-ExternalTrack $library $playback.Track)) {
                        Stop-AuxTrack
                        Write-Receipt $playbackReceipt $playback.Id 'idle' 0
                        $playback = $null
                    }
                    $status = 'ok'
                }
                else {
                    Write-Receipt $receipt $request.Id 'open' 0
                    $selection = Show-ImportDialog $request.Kind
                    if ($selection -and $request.Kind -eq 'register') {
                        $count = Add-ExternalLibrary $library $selection.Root
                        $status = 'ok'
                    }
                    elseif ($selection) {
                        $result = Import-Selection $selection $tracks
                        $count = $result.Count
                        $status = if ($result.Failed -and -not $count) { 'error' } else { 'ok' }
                        Write-Host ((Get-ImportText '已导入 {0} 首歌曲。' 'Imported {0} song(s).') -f $count)
                    }
                }
            }
            catch {
                Write-Warning $_.Exception.Message
                $status = 'error'
            }
            Write-Receipt $receipt $request.Id $status $count
        }
        if ($playback) {
            if ($clock.Elapsed.TotalSeconds - $playback.LastSync -gt 12) {
                Stop-AuxTrack
                Write-Receipt $playbackReceipt $playback.Id 'idle' 0
                $playback = $null
            }
        }
        if ($playback) {
            Pump-AuxTrack
            $state = Get-AuxTrackState
            if ($state -cne $playback.Status) {
                Write-Receipt $playbackReceipt $playback.Id $state 0
                $playback.Status = $state
            }
            if ($state -in 'idle', 'error') { $playback = $null }
        }
        if ($Tray) { [Windows.Forms.Application]::DoEvents() }
        Start-Sleep -Milliseconds 350
    }
}
finally {
    Stop-AuxTrack
    if ($playback) { Write-Receipt $playbackReceipt $playback.Id 'idle' 0 }
    if ($trayIcon) { $trayIcon.Visible = $false; $trayIcon.Dispose() }
    if ($menu) { $menu.Dispose() }
    if ($locked) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
