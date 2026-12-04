# ecfan-core.ps1 - shared functions for AcerFan (dot-source this file).
# Target: Acer laptops with Quanta EC firmware "ITE EC-V14.0 QUANTA".
# EC extended RAM commands on ports 0x62/0x66:  0x92 = read XRAM[hi,lo]   0x93 = write XRAM[hi,lo]=val
# Live fan table: XRAM 0x0800, 10 rows x 9 bytes: step, CPU-up, CPU-down, GPU-up, GPU-down, rpmA(hi,lo), rpmB(hi,lo)

$script:TableBase = 0x0800
$script:TableLen  = 90
$script:NbfcLib   = 'C:\Program Files (x86)\NoteBook FanControl\Plugins\OpenHardwareMonitorLib.dll'

# Stock tables copied from EC firmware V14.0 ROM 0x6795 (FANT mode 0 / 1 / 2)
$script:StockHex = @{
    0 = '002f002e0000000000','01322c3227079e079e','023730362f08340834','033a343c3308fc08fc','043e38413709c409c4','05423b463d0abe0a8c','06643f64420bb80bb8','077f7f7f7f0bb80bb8','087f7f7f7f0bb80bb8','097f7f7f7f0cb20cb2'
    1 = '002f002e0000000000','01322c3227079e079e','023730362f08340834','033a343c3308fc08fc','043e38413709c409c4','05423b463d0abe0a8c','06543f4b420bb80bb8','07644764470cb20cb2','087f7f7f7f0cb20cb2','097f7f7f7f0cb20cb2'
    2 = '002f002e0000000000','01322c3227079e079e','023730362f08340834','033a343c3308fc08fc','043e38413709c409c4','05423b463d0abe0a8c','064c3f4c420bb80bb8','07544754470cb20cb2','08644f644f0fa00fa0','097f7f7f7f0fa00fa0'
}

function Open-EC {
    $asm = [Reflection.Assembly]::LoadFrom($script:NbfcLib)
    $script:R0 = $asm.GetType('OpenHardwareMonitor.Hardware.Ring0')
    $F = [Reflection.BindingFlags]'Static,Public,NonPublic'
    $script:R0.GetMethod('Open', $F).Invoke($null, $null) | Out-Null
    if (-not $script:R0.GetProperty('IsOpen', $F).GetValue($null, $null)) { throw "EC driver did not open" }
    $script:mIn   = $script:R0.GetMethod('ReadIoPort', $F)
    $script:mOut  = $script:R0.GetMethod('WriteIoPort', $F)
    $script:mLock = $script:R0.GetMethod('WaitIsaBusMutex', $F)
    $script:mFree = $script:R0.GetMethod('ReleaseIsaBusMutex', $F)
}

function InB([int]$p)          { [int]$script:mIn.Invoke($null, @([uint32]$p)) }
function OutB([int]$p, [int]$v) { $script:mOut.Invoke($null, @([uint32]$p, [byte]$v)) | Out-Null }
function WaitIBF { for ($i = 0; $i -lt 500; $i++) { if (-not ((InB 0x66) -band 2)) { return }; Start-Sleep -Milliseconds 2 }; throw "EC busy (IBF stuck)" }
function WaitOBF { for ($i = 0; $i -lt 500; $i++) { if ((InB 0x66) -band 1) { return }; Start-Sleep -Milliseconds 2 }; throw "EC did not answer (OBF)" }
function Flush   { for ($i = 0; $i -lt 16 -and ((InB 0x66) -band 1); $i++) { InB 0x62 | Out-Null } }

# Each EC transaction holds the shared ISA-bus mutex (honoured by NBFC, HWiNFO, LHM...) for as short as possible.
function Invoke-Locked([scriptblock]$body) {
    $got = $false
    try { $got = [bool]$script:mLock.Invoke($null, @([int]200)) } catch { }
    try { & $body } finally { if ($got) { try { $script:mFree.Invoke($null, $null) | Out-Null } catch { } } }
}

function XRead([int]$a) {
    for ($try = 1; ; $try++) {
        try {
            return Invoke-Locked {
                Flush; WaitIBF; OutB 0x66 0x92
                WaitIBF; OutB 0x62 (($a -shr 8) -band 0xFF)
                WaitIBF; OutB 0x62 ($a -band 0xFF)
                WaitOBF; InB 0x62
            }
        } catch { if ($try -ge 3) { throw }; Start-Sleep -Milliseconds 20 }
    }
}

# Standard ACPI EC read (command 0x80, 8-bit address). Safe on any ACPI-compliant EC.
function ECRead([int]$a) {
    for ($try = 1; ; $try++) {
        try {
            return Invoke-Locked {
                Flush; WaitIBF; OutB 0x66 0x80
                WaitIBF; OutB 0x62 ($a -band 0xFF)
                WaitOBF; InB 0x62
            }
        } catch { if ($try -ge 3) { throw }; Start-Sleep -Milliseconds 20 }
    }
}

function XWrite([int]$a, [int]$v) {
    if ($a -lt $script:TableBase -or $a -ge ($script:TableBase + $script:TableLen)) { throw ("Refusing to write outside the fan table: 0x{0:X4}" -f $a) }
    Invoke-Locked {
        WaitIBF; OutB 0x66 0x93
        WaitIBF; OutB 0x62 (($a -shr 8) -band 0xFF)
        WaitIBF; OutB 0x62 ($a -band 0xFF)
        WaitIBF; OutB 0x62 $v
        WaitIBF
    }
}

function Read-Table { ,(0..($script:TableLen - 1) | ForEach-Object { XRead ($script:TableBase + $_) }) }
function Test-Signature($t) { foreach ($s in 0..9) { if ($t[$s * 9] -ne $s) { return $false } }; return $true }

function Get-StockTable([int]$mode) {
    if (-not $script:StockHex.ContainsKey($mode)) { $mode = 1 }
    $out = New-Object int[] 90
    for ($s = 0; $s -lt 10; $s++) { $h = $script:StockHex[$mode][$s]; for ($k = 0; $k -lt 9; $k++) { $out[$s * 9 + $k] = [Convert]::ToInt32($h.Substring($k * 2, 2), 16) } }
    ,$out
}

# Profile JSON: { "name": "...", "steps": [ { "cpuUp":65, "cpuDown":0, "gpuUp":58, "gpuDown":0, "rpm":0 }, ... 10 entries ] }
function Test-Profile($p) {
    if (-not $p.steps -or $p.steps.Count -ne 10) { return "profile must have exactly 10 steps" }
    $maxRpm = 0; $prevRpm = -1
    for ($s = 0; $s -lt 10; $s++) {
        $r = $p.steps[$s]
        foreach ($f in 'cpuUp','cpuDown','gpuUp','gpuDown','rpm') { if ($null -eq $r.$f) { return "step $s missing '$f'" } }
        foreach ($f in 'cpuUp','gpuUp') { if ($r.$f -lt 40 -or $r.$f -gt 127) { return "step ${s}: $f must be 40..127" } }
        foreach ($f in 'cpuDown','gpuDown') { if ($r.$f -lt 0 -or $r.$f -gt 127) { return "step ${s}: $f must be 0..127" } }
        # Hysteresis only matters when the step changes fan speed (Acer's own table has same-speed filler rows).
        $audible = ($s -ge 1) -and ($r.rpm -ne $p.steps[$s - 1].rpm)
        if ($audible -and $r.cpuDown -ge $p.steps[$s - 1].cpuUp -and $p.steps[$s - 1].cpuUp -lt 127) { return "step ${s}: cpuDown must be below step $($s-1) cpuUp (hysteresis)" }
        if ($audible -and $r.gpuDown -ge $p.steps[$s - 1].gpuUp -and $p.steps[$s - 1].gpuUp -lt 127) { return "step ${s}: gpuDown must be below step $($s-1) gpuUp (hysteresis)" }
        if ($r.rpm -lt 0 -or $r.rpm -gt 4500) { return "step ${s}: rpm must be 0..4500" }
        if ($r.rpm -lt $prevRpm) { return "step ${s}: rpm must not decrease" }
        $prevRpm = $r.rpm; if ($r.rpm -gt $maxRpm) { $maxRpm = $r.rpm }
    }
    # Safety: the curve must reach >= 3000 rpm (Acer's own quietest mode tops out at 3000), and the step that gets
    # there must trigger by CPU 100 C / GPU 90 C.
    $top = $null
    for ($s = 1; $s -lt 10; $s++) { if ($p.steps[$s].rpm -ge 3000) { $top = $s; break } }
    if ($null -eq $top) { return "safety: curve must reach at least 3000 rpm" }

    for ($s = 0; $s -lt $top; $s++) {
        if ($p.steps[$s].cpuUp -gt 100) { return "safety: step $s CPU-up above 100 C would keep the fans below 3000 rpm" }
        if ($p.steps[$s].gpuUp -gt 90)  { return "safety: step $s GPU-up above 90 C would keep the fans below 3000 rpm" }
    }
    return $null
}

function ConvertTo-TableBytes($p) {
    $out = New-Object int[] 90
    for ($s = 0; $s -lt 10; $s++) {
        $r = $p.steps[$s]; $rpm = [int]$r.rpm
        $row = @($s, [int]$r.cpuUp, [int]$r.cpuDown, [int]$r.gpuUp, [int]$r.gpuDown, (($rpm -shr 8) -band 0xFF), ($rpm -band 0xFF), (($rpm -shr 8) -band 0xFF), ($rpm -band 0xFF))
        for ($k = 0; $k -lt 9; $k++) { $out[$s * 9 + $k] = $row[$k] }
    }
    ,$out
}

# Writes only the bytes that differ, then verifies the whole table. Returns number of bytes written.
function Write-Table($desired) {
    $cur = Read-Table
    if (-not (Test-Signature $cur)) { throw "Live fan table signature not recognised - nothing written" }
    $n = 0
    for ($i = 0; $i -lt 90; $i++) { if ($cur[$i] -ne $desired[$i]) { XWrite ($script:TableBase + $i) $desired[$i]; $n++ } }
    $chk = Read-Table
    for ($i = 0; $i -lt 90; $i++) { if ($chk[$i] -ne $desired[$i]) { throw ("Verify failed at +{0} (got 0x{1:X2}, want 0x{2:X2})" -f $i, $chk[$i], $desired[$i]) } }
    $n
}

function Show-FanTable($t) {
    "step  CPU up/down  GPU up/down   rpm"
    for ($s = 0; $s -lt 10; $s++) { $o = $s * 9; "{0,4}  {1,5} /{2,4}  {3,5} /{4,4}  {5,5}" -f $t[$o], $t[$o+1], $t[$o+2], $t[$o+3], $t[$o+4], ($t[$o+5] * 256 + $t[$o+6]) }
}
