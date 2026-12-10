param(
    [string]$ForeverPath,
    [switch]$Lupa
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
if (!(Test-Path -LiteralPath $installedToc -PathType Leaf) -or
    (Compare-Object $toc @(Get-Content -LiteralPath $installedToc) -SyncWindow 0)) {
    throw 'The installed TOC differs or is missing. Close WoW and perform a full install.'
}
$luaFiles = @($toc | Where-Object { $_ -match '^\w+\.lua$' })
foreach ($name in $luaFiles) {
    if (!(Test-Path -LiteralPath (Join-Path $destination $name) -PathType Leaf)) {
        throw "The install is missing $name. Close WoW and perform a full install."
    }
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
    $changed = @($orderedFiles | Where-Object {
        $disk = [IO.File]::ReadAllBytes((Join-Path $destination $_))
        [Convert]::ToBase64String($disk) -cne [Convert]::ToBase64String($sources[$_])
    })
    if (!$changed.Count) {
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
    Write-Output "Synced $($changed -join ', '). Backup: $backup"
    Write-Output "Ready for /reload. Expected addon build ID in /mw status: $buildID"
} finally {
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
