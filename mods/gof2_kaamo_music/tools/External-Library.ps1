#requires -Version 5.1

function Write-ExternalLibraryFile([string]$Path, [string]$Contents) {
    $temporary = $Path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    try {
        [IO.File]::WriteAllText($temporary, $Contents, [Text.UTF8Encoding]::new($false))
        for ($attempt = 0; $attempt -lt 8; $attempt++) {
            try {
                if ([IO.File]::Exists($Path)) {
                    [IO.File]::Replace($temporary, $Path, [System.Management.Automation.Language.NullString]::Value)
                }
                else { [IO.File]::Move($temporary, $Path) }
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

function Test-ExternalLibraryDirectory([string]$Path) {
    try {
        return [IO.Directory]::Exists($Path) -and
            -not ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint)
    }
    catch [IO.IOException] { return $false }
    catch [UnauthorizedAccessException] { return $false }
}

function Get-ExternalTrackKey([string]$LibraryId, [string]$Relative) {
    $hash = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($LibraryId + '/' + $Relative.ToLowerInvariant())
        return [BitConverter]::ToString($hash.ComputeHash($bytes), 0, 16).Replace('-', '').ToLowerInvariant()
    }
    finally { $hash.Dispose() }
}

function Initialize-ExternalLibrary([string]$Mod) {
    $inbox = Get-SafeDirectory $Mod 'import'
    $localSettings = Join-Path $inbox 'libraries.private.json'
    $catalog = Join-Path $inbox 'libraries.json'
    $entries = @()
    if ([IO.File]::Exists($localSettings)) {
        $saved = ConvertFrom-Json ([IO.File]::ReadAllText($localSettings, [Text.Encoding]::UTF8))
        if ($saved.version -ne 1) { throw 'Unknown external music library registry version.' }
        foreach ($entry in $saved.libraries) {
            if ($entry.id -cmatch '^[0-9a-f]{32}$' -and $entry.name -and
                $entry.path -match '^(?:[a-zA-Z]:[\\/]|\\\\[^\\])') {
                $entries += $entry
            }
        }
    }
    $state = @{
        Settings = $localSettings
        Catalog = $catalog
        Libraries = $entries
        Index = @{}
        LastCatalog = $null
    }
    Update-ExternalLibrary $state
    return $state
}

function Save-ExternalLibraryRegistration($State) {
    $saved = @{ version = 1; libraries = @($State.Libraries) }
    Write-ExternalLibraryFile $State.Settings (ConvertTo-Json -InputObject $saved -Compress -Depth 4)
}

function Update-ExternalLibrary($State) {
    $libraries = [Collections.Generic.List[object]]::new()
    $tracks = [Collections.Generic.List[object]]::new()
    $index = @{}
    foreach ($library in $State.Libraries) {
        $available = Test-ExternalLibraryDirectory $library.path
        $files = @()
        if ($available) {
            try { $files = @(Get-LibraryFiles ([IO.DirectoryInfo]::new($library.path)) | Sort-Object FullName) }
            catch [IO.IOException] { $available = $false }
            catch [UnauthorizedAccessException] { $available = $false }
        }
        $libraries.Add([ordered]@{ id = $library.id; name = $library.name; available = $available })
        if (-not $available) { continue }

        $root = $library.path.TrimEnd('\', '/') + '\'
        foreach ($file in $files) {
            if (-not $file.FullName.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { continue }
            $relative = $file.FullName.Substring($root.Length).Replace('\', '/')
            $trackId = Get-ExternalTrackKey $library.id $relative
            $tracks.Add([ordered]@{ id = $trackId; library = $library.id; name = $file.Name; relative = $relative })
            $index[$trackId] = @{ File = $file.FullName; Library = $library.id; Root = $root }
        }
    }
    $catalog = [ordered]@{ libraries = $libraries.ToArray(); tracks = $tracks.ToArray() }
    $data = ConvertTo-Json -InputObject $catalog -Depth 5 -Compress
    if ($data -cne $State.LastCatalog) {
        $catalog['revision'] = [guid]::NewGuid().ToString('N')
        Write-ExternalLibraryFile $State.Catalog (ConvertTo-Json -InputObject $catalog -Depth 5 -Compress)
        $State.LastCatalog = $data
    }
    $State.Index = $index
}

function Add-ExternalLibrary($State, [IO.DirectoryInfo]$Root) {
    $path = $Root.FullName.TrimEnd('\', '/')
    if ($path -match '^[a-zA-Z]:$') { $path += '\' }
    if (-not (Test-ExternalLibraryDirectory $path)) { throw 'The selected music folder is unavailable.' }

    $entry = $State.Libraries | Where-Object { $_.path -eq $path } | Select-Object -First 1
    if (-not $entry) {
        $baseName = $Root.Name.TrimEnd('\', '/', ':')
        if (-not $baseName) { $baseName = $path }
        $name = $baseName
        $names = @($State.Libraries | ForEach-Object { $_.name })
        for ($number = 2; $name -in $names; $number++) { $name = "$baseName ($number)" }
        $entry = [pscustomobject]@{ id = [guid]::NewGuid().ToString('N'); name = $name; path = $path }
        $previous = $State.Libraries
        $State.Libraries = @($previous) + $entry
        try { Save-ExternalLibraryRegistration $State }
        catch { $State.Libraries = $previous; throw }
    }
    Update-ExternalLibrary $State
    return @($State.Index.Values | Where-Object { $_.Library -eq $entry.id }).Count
}

function Remove-ExternalLibrary($State, [string]$Id) {
    if ($Id -cnotmatch '^[0-9a-f]{32}$') { return $false }
    $previous = $State.Libraries
    $remaining = @($previous | Where-Object { $_.id -cne $Id })
    if ($remaining.Count -eq $previous.Count) { return $false }
    $State.Libraries = $remaining
    try { Save-ExternalLibraryRegistration $State }
    catch { $State.Libraries = $previous; throw }
    Update-ExternalLibrary $State
    return $true
}

function Find-ExternalTrack($State, [string]$Id) {
    if ($Id -cnotmatch '^[0-9a-f]{32}$') { return }
    $record = $State.Index[$Id]
    if (-not $record -or -not [IO.File]::Exists($record.File)) { return }
    $file = [IO.FileInfo]::new($record.File)
    if (-not (Test-AudioFile $file)) { return }

    # Validate the access path again before handing it to the audio player.
    for ($folder = $file.Directory; $folder; $folder = $folder.Parent) {
        $path = $folder.FullName.TrimEnd('\', '/') + '\'
        if (-not $path.StartsWith($record.Root, [StringComparison]::OrdinalIgnoreCase) -or
            -not (Test-ExternalLibraryDirectory $folder.FullName)) { return }
        if ($path -ieq $record.Root) { return $file.FullName }
    }
}
