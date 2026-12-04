# install.ps1 - installs AcerFan.
#   Service files -> C:\ProgramData\AcerFan         (runs as SYSTEM from the "AcerFan" scheduled task)
#   Your files    -> C:\Users\Public\Documents\AcerFan   (profile.json, status.json, editor.html)
# Run from an ADMIN prompt, from the folder you downloaded:
#   powershell -ExecutionPolicy Bypass -File .\service\install.ps1          (add -Force on an untested model)
param([switch]$Force)
$ErrorActionPreference = 'Stop'
$src      = $PSScriptRoot
$dst      = 'C:\ProgramData\AcerFan'
$userDir  = Join-Path $env:PUBLIC 'Documents\AcerFan'
$TaskName = 'AcerFan'

if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Run this from an administrator prompt (right-click Command Prompt or Terminal > Run as administrator)."
}
if (-not (Test-Path 'C:\Program Files (x86)\NoteBook FanControl\Plugins\OpenHardwareMonitorLib.dll')) {
    throw "NoteBook FanControl 1.6.x is required for its EC driver library (see README > Requirements)."
}

# 0) Known hardware only, unless -Force. The extended EC commands are specific to this Quanta firmware.
#    Models are listed by SHA-256 of the lower-cased Win32_ComputerSystem model string.
$known = @(
)
$model = (Get-CimInstance Win32_ComputerSystem).Model
$sha   = [Security.Cryptography.SHA256]::Create()
$id    = ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($model.Trim().ToLowerInvariant())) | ForEach-Object { $_.ToString('x2') }) -join ''
if ($known -notcontains $id -and -not $Force) {
    throw "Untested model (id $id). Run tools\compat-dump.ps1 and open a compatibility report, or re-run with -Force if you know your EC firmware matches."
}

# 1) Pre-flight: driver opens, the EC answers the extended RAM commands, the live fan table is where we expect.
. "$src\ecfan-core.ps1"
Open-EC
$t = Read-Table
if (-not (Test-Signature $t)) { throw "Live fan table not recognised on this machine - not installing. Please open a compatibility report instead (see CONTRIBUTING.md)." }
"Pre-flight OK. EC mode=0x{0:X2}, step={1}." -f (XRead 0x0554), (XRead 0x0555)

# 2) Stop the old task (reinstall / upgrade).
if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
}
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*ecfand.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

# 3) NBFC's own service would fight over the EC - stop and disable it (we only borrow its driver library).
$svc = Get-Service -Name NbfcService -ErrorAction SilentlyContinue
if ($svc) {
    if ($svc.Status -ne 'Stopped') { Stop-Service NbfcService -Force }
    Set-Service NbfcService -StartupType Disabled
    "NBFC service stopped and disabled."
}

# 4) Service files.
New-Item -ItemType Directory -Force -Path $dst | Out-Null
Copy-Item "$src\ecfan-core.ps1", "$src\ecfand.ps1", "$src\uninstall.ps1", "$src\status.ps1" -Destination $dst -Force

# 5) User files. Existing profile.json is kept (also migrated from v0.0 location in ProgramData).
New-Item -ItemType Directory -Force -Path $userDir | Out-Null
if (-not (Test-Path "$userDir\profile.json")) {
    if (Test-Path "$dst\profile.json") { Move-Item "$dst\profile.json" "$userDir\profile.json" }
    else { Copy-Item "$src\profile.json" "$userDir\profile.json" }
}
$p = Get-Content "$userDir\profile.json" -Raw | ConvertFrom-Json
$err = Test-Profile $p
if ($err) { Copy-Item "$src\profile.json" "$userDir\profile.json" -Force; "Existing profile was invalid ($err) - replaced with the default Quiet profile." }
$editor = Join-Path (Split-Path $src -Parent) 'editor\editor.html'
if (Test-Path $editor) { Copy-Item $editor $userDir -Force }
# Let normal (non-admin) users save profiles from the editor. The service validates every profile before use.
& icacls.exe $userDir /grant '*S-1-5-32-545:(OI)(CI)M' | Out-Null
"Your files: $userDir"

# 6) Scheduled task: SYSTEM, at startup, no time limit, restart if it ever stops.
$action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$dst\ecfand.ps1`""
$trigger   = New-ScheduledTaskTrigger -AtStartup
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
               -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings `
    -Description 'AcerFan: keeps a custom fan curve applied to the embedded controller.' | Out-Null
Start-ScheduledTask -TaskName $TaskName
Start-Sleep -Seconds 6

"Installed. Open $userDir\editor.html to edit your curve."
if (Test-Path "$dst\log.txt") { "Log:"; Get-Content "$dst\log.txt" -Tail 4 }
