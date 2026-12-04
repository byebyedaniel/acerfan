# compat-dump.ps1 - READ-ONLY. Collects what's needed for a compatibility report. Writes nothing to the EC.
# Run from an ADMIN prompt, from the repo folder:
#   powershell -ExecutionPolicy Bypass -File .\tools\compat-dump.ps1 > compat.txt
# Then attach compat.txt to a "Compatibility report" issue on GitHub.
#
# By default it only uses the standard ACPI EC read command (0x80), which every EC supports.
# Add -Extended to also read the fan table with the Quanta 0x92 command. Only do that on a supported
# laptop or when asked: on other EC firmware, 0x92 may mean something else.
param([switch]$Extended)
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'service\ecfan-core.ps1')

$cs   = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS
"AcerFan compatibility dump  {0:yyyy-MM-dd HH:mm}" -f (Get-Date)
"Manufacturer : $($cs.Manufacturer)"
"Model        : $($cs.Model)"
"BIOS version : $($bios.SMBIOSBIOSVersion)  ($($bios.ReleaseDate))"
"Windows      : $([Environment]::OSVersion.VersionString)"
""

Open-EC
"Standard EC registers 0x00-0xFF (ACPI read command 0x80):"
"   | 00 01 02 03 04 05 06 07 08 09 0A 0B 0C 0D 0E 0F"
for ($r = 0; $r -lt 256; $r += 16) {
    "{0:X2} | {1}" -f $r, ((0..15 | ForEach-Object { '{0:X2}' -f (ECRead ($r + $_)) }) -join ' ')
}
""
if (-not $Extended) { "Fan table not read (add -Extended only on a supported laptop)."; exit }
$t = Read-Table
"Fan table at XRAM 0x0800 (signature ok: $(Test-Signature $t)):"
Show-FanTable $t
""
"Raw 0x0800-0x0859:"
for ($s = 0; $s -lt 10; $s++) { ($t[($s*9)..($s*9+8)] | ForEach-Object { '{0:X2}' -f $_ }) -join ' ' }
