param(
    [string]$ForeverPath,
    [switch]$Lupa,
    # Install a changed TOC and new files; only allowed while this client's WoW is closed.
    [switch]$Full
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$source = Join-Path $repo 'addon\MetalWars'
$registryPath = 'HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft'
if (!$ForeverPath) {
    $ForeverPath = (Get-ItemProperty -LiteralPath $registryPath).InstallPath
}
$client = (Resolve-Path -LiteralPath $ForeverPath).ProviderPath
$exe = Join-Path $client 'Wow.exe'
if ((Split-Path -Leaf $client) -ne '_forever_' -or !(Test-Path -LiteralPath $exe -PathType Leaf)) {
    throw "Expected a Forever client directory containing Wow.exe: $client"
}

$interface = Join-Path $client 'Interface'
$destination = Join-Path $interface 'AddOns\MetalWars'
$sourceToc = Join-Path $source 'MetalWars.toc'
$installedToc = Join-Path $destination 'MetalWars.toc'
$toc = @(Get-Content -LiteralPath $sourceToc)
$luaFiles = @($toc | Where-Object { $_ -match '^\w+\.lua$' })
$tocChanged = !(Test-Path -LiteralPath $installedToc -PathType Leaf) -or
    [bool](Compare-Object $toc @(Get-Content -LiteralPath $installedToc) -SyncWindow 0)
$missing = @($luaFiles | Where-Object { !(Test-Path -LiteralPath (Join-Path $destination $_) -PathType Leaf) })
if ($tocChanged -or $missing.Count) {
    if (!$Full) {
        throw 'The installed TOC or file list differs. Close WoW and run again with -Full.'
    }
    $running = @(Get-Process -Name Wow -ErrorAction SilentlyContinue | Where-Object {
        !$_.Path -or $_.Path.StartsWith($client, [StringComparison]::OrdinalIgnoreCase)
    })
    if ($running.Count) { throw 'WoW is running from this client. Close it before a full install.' }
    New-Item -ItemType Directory -Force -Path $destination | Out-Null
}

$utf8 = [Text.UTF8Encoding]::new($false)
$coreStamp = 'MW.buildID = "release"'
$mutex = [Threading.Mutex]::new($false, 'MetalWarsDevSync')
if (!$mutex.WaitOne(0)) {
    $mutex.Dispose()
    throw 'Another MetalWars sync is running.'
}
try {
    $tocHash = (Get-FileHash -LiteralPath $sourceToc).Hash
    $sources = @{}
    foreach ($name in $luaFiles) {
        $sources[$name] = [IO.File]::ReadAllBytes((Join-Path $source $name))
    }

    $checkArgs = @((Join-Path $PSScriptRoot 'check.py'), '--runtime-only')
    if ($Lupa) { $checkArgs += '--lupa' }
    & python @checkArgs
    if ($LASTEXITCODE -ne 0) { throw 'Repository checks failed. No files were synced.' }

    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $manifest = @("MetalWars.toc $tocHash")
        foreach ($name in $luaFiles) {
            $hash = [BitConverter]::ToString($sha.ComputeHash($sources[$name])).Replace('-', '')
            if ((Get-FileHash -LiteralPath (Join-Path $source $name)).Hash -ne $hash) {
                throw "Source changed during checks: $name. Run sync again."
            }
            $manifest += "$name $hash"
        }
        if ((Get-FileHash -LiteralPath $sourceToc).Hash -ne $tocHash) {
            throw 'The TOC changed during checks. Run sync again.'
        }
        $buildID = [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes(($manifest -join "`n"))))
        $buildID = 'dev-' + $buildID.Replace('-', '').Substring(0, 12).ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }

    $core = $utf8.GetString($sources['Core.lua'])
    if (!$core.Contains($coreStamp)) { throw 'Missing build ID placeholder in Core.lua.' }
    $sources['Core.lua'] = $utf8.GetBytes($core.Replace($coreStamp, ('MW.buildID = "' + $buildID + '"')))
    $orderedFiles = @($luaFiles | Where-Object { $_ -ne 'Core.lua' }) + 'Core.lua'
    # New files start empty so they are staged, replaced and verified like the others.
    foreach ($name in $missing) { [IO.File]::WriteAllBytes((Join-Path $destination $name), [byte[]]@()) }
    $changed = @($orderedFiles | Where-Object {
        $disk = [IO.File]::ReadAllBytes((Join-Path $destination $_))
        [Convert]::ToBase64String($disk) -cne [Convert]::ToBase64String($sources[$_])
    })
    if (!$changed.Count -and !$tocChanged) {
        Write-Output "Already synced. Addon build ID $buildID"
        return
    }

    $backup = Join-Path $interface ('MetalWars-dev-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
    New-Item -ItemType Directory -Path $backup | Out-Null
    $replaced = @()
    try {
        foreach ($name in $changed) {
            $staged = Join-Path $backup "$name.new"
            [IO.File]::WriteAllBytes($staged, $sources[$name])
        }
        foreach ($name in $changed) {
            $installed = Join-Path $destination $name
            [IO.File]::Replace((Join-Path $backup "$name.new"), $installed, (Join-Path $backup $name))
            $replaced += $name
            $disk = [IO.File]::ReadAllBytes($installed)
            if ([Convert]::ToBase64String($disk) -cne [Convert]::ToBase64String($sources[$name])) {
                throw "Installed file verification failed: $name"
            }
        }
    } catch {
        foreach ($name in $replaced) {
            [IO.File]::Replace((Join-Path $backup $name), (Join-Path $destination $name), (Join-Path $backup "$name.failed"))
        }
        throw
    }
    if ($tocChanged) {
        # The TOC goes last, after every file it lists is in place.
        if (Test-Path -LiteralPath $installedToc -PathType Leaf) {
            Copy-Item -LiteralPath $installedToc -Destination (Join-Path $backup 'MetalWars.toc')
        }
        Copy-Item -LiteralPath $sourceToc -Destination $installedToc -Force
        $changed += 'MetalWars.toc'
    }
    Write-Output "Synced $($changed -join ', '). Backup: $backup"
    if ($tocChanged) {
        Write-Output "Full install done. Start WoW; expected addon build ID in /mw status: $buildID"
    } else {
        Write-Output "Ready for /reload. Expected addon build ID in /mw status: $buildID"
    }
} finally {
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
