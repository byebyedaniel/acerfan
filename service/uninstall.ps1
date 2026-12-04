# uninstall.ps1 - removes the AcerFan task and puts the stock fan table back.
# Run from an ADMIN prompt:  powershell -ExecutionPolicy Bypass -File "C:\ProgramData\AcerFan\uninstall.ps1"
$ErrorActionPreference = 'Stop'
$TaskName = 'AcerFan'

if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    "Task removed."
}
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*ecfand.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }

. "$PSScriptRoot\ecfan-core.ps1"
Open-EC
$mode = (XRead 0x0554) -band 0x0F
$n = Write-Table (Get-StockTable $mode)
"Stock table for fan mode $mode restored ($n bytes changed). A reboot also restores it."
""
"Left in place (delete them if you like):"
"  $PSScriptRoot"
"  $(Join-Path $env:PUBLIC 'Documents\AcerFan')"
"NBFC's service is still disabled; re-enable it in services.msc if you use NBFC."
