# status.ps1 - read-only: task state, live temps/fans, the live fan table and recent log lines.
# Run from an ADMIN prompt:  powershell -ExecutionPolicy Bypass -File "C:\ProgramData\AcerFan\status.ps1"
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\ecfan-core.ps1"
$task = Get-ScheduledTask -TaskName 'AcerFan' -ErrorAction SilentlyContinue
"Task: " + $(if ($task) { $task.State } else { 'not installed' })
Open-EC
"EC mode={0}  step={1}  CPU={2} C  GPU={3} C  fanA={4} rpm  fanB={5} rpm" -f ((XRead 0x0554) -band 0x0F), (XRead 0x0555), (XRead 0x0558), (XRead 0x0559), ((XRead 0x055C) * 256 + (XRead 0x055D)), ((XRead 0x056A) * 256 + (XRead 0x056B))
""
Show-FanTable (Read-Table)
""
if (Test-Path "$PSScriptRoot\log.txt") { "Last log lines:"; Get-Content "$PSScriptRoot\log.txt" -Tail 10 }
