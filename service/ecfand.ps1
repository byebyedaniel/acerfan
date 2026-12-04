# ecfand.ps1 - AcerFan background service (runs as SYSTEM from a scheduled task).
# Keeps the profile in C:\Users\Public\Documents\AcerFan\profile.json applied to the EC's live fan table,
# re-applying after boot, sleep/wake, charger events or whenever the EC reloads its stock table.
# Writes status.json next to the profile every 10 s so editor.html can show live temps.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\ecfan-core.ps1"

$UserDir     = Join-Path $env:PUBLIC 'Documents\AcerFan'
$ProfileFile = Join-Path $UserDir 'profile.json'
$StatusFile  = Join-Path $UserDir 'status.json'
$LogFile     = Join-Path $PSScriptRoot 'log.txt'
$TickSec     = 10          # status refresh
$CheckEvery  = 3           # table check every 3 ticks (30 s)

function Log([string]$m) {
    try {
        if ((Test-Path $LogFile) -and (Get-Item $LogFile).Length -gt 1MB) { Move-Item $LogFile "$LogFile.old" -Force }
        Add-Content -Path $LogFile -Value ("{0:yyyy-MM-dd HH:mm:ss}  {1}" -f (Get-Date), $m)
    } catch { }
}

function Load-Profile {
    $p = Get-Content $ProfileFile -Raw | ConvertFrom-Json
    $script:ProfileTime = (Get-Item $ProfileFile).LastWriteTimeUtc
    $err = Test-Profile $p
    if ($err) { throw "profile.json rejected: $err" }
    $script:ProfileName = $p.name
    $script:Desired     = ConvertTo-TableBytes $p
}

function Write-Status {
    $s = [ordered]@{
        time        = (Get-Date).ToString('o')
        profile     = $script:ProfileName
        profileOk   = $script:ProfileOk
        lastError   = $script:LastError
        lastApplied = $script:LastApplied
        mode        = (XRead 0x0554) -band 0x0F
        step        = XRead 0x0555
        cpu         = XRead 0x0558
        gpu         = XRead 0x0559
        fanA        = (XRead 0x055C) * 256 + (XRead 0x055D)
        fanB        = (XRead 0x056A) * 256 + (XRead 0x056B)
    }
    $tmp = "$StatusFile.tmp"
    ($s | ConvertTo-Json -Compress) | Set-Content -Path $tmp -Encoding UTF8
    Move-Item $tmp $StatusFile -Force
}

Log "---- AcerFan starting (pid $PID)"
$script:Desired = $null; $script:ProfileName = $null; $script:ProfileTime = $null
$script:ProfileOk = $false; $script:LastError = $null; $script:LastApplied = $null
$opened = $false; $tick = 0
$quick = @(1, 3, 14, 15, 60)   # row0 CPU/GPU-up, row1 rpm, row6 rpm low byte

while ($true) {
    try {
        if (-not $opened) { Open-EC; $opened = $true; Log ("EC opened. mode=0x{0:X2} step={1}" -f (XRead 0x0554), (XRead 0x0555)) }

        $changed = (Test-Path $ProfileFile) -and ((Get-Item $ProfileFile).LastWriteTimeUtc -ne $script:ProfileTime)
        if ($changed) {
            try {
                Load-Profile
                $script:ProfileOk = $true; $script:LastError = $null
                Log "Loaded profile '$($script:ProfileName)'"
                $n = Write-Table $script:Desired
                $script:LastApplied = (Get-Date).ToString('o')
                Log "Applied profile ($n bytes changed)"
            } catch {
                # Keep whatever profile was applied before; report the problem to the editor.
                $script:ProfileOk = $false; $script:LastError = $_.Exception.Message
                Log "ERROR: $($script:LastError)"
            }
        } elseif ($script:Desired -and ($tick % $CheckEvery -eq 0)) {
            $drift = $false
            foreach ($o in $quick) { if ((XRead ($script:TableBase + $o)) -ne $script:Desired[$o]) { $drift = $true; break } }
            if ($drift) {
                $n = Write-Table $script:Desired
                $script:LastApplied = (Get-Date).ToString('o')
                Log ("EC table had been reset (mode=0x{0:X2}); re-applied ({1} bytes)" -f (XRead 0x0554), $n)
            }
        }
        Write-Status
    } catch {
        $script:LastError = $_.Exception.Message
        Log "ERROR: $($script:LastError)"
        if ($script:LastError -like '*driver*') { $opened = $false }
    }
    $tick++
    Start-Sleep -Seconds $TickSec
}
