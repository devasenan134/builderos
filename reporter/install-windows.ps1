# Run the live reporter in the background on this PC, now and at every logon.
# Usage: install-windows.ps1 <folder holding live.py>
param([string]$From = $PSScriptRoot)
$dir = "$env:LOCALAPPDATA\BuilderOS"
New-Item -ItemType Directory -Force $dir | Out-Null
$python = (Get-ChildItem "$env:LOCALAPPDATA\Python\*\pythonw.exe" | Select-Object -First 1).FullName
if (-not $python) { throw 'pythonw.exe not found' }
Stop-ScheduledTask -TaskName BuilderOSLive -ErrorAction SilentlyContinue
Copy-Item "$From\live.py", "$From\team.py", "$From\connect.py" $dir -Force
$action = New-ScheduledTaskAction -Execute $python -Argument "`"$dir\live.py`""
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit 0 -RestartCount 99 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName BuilderOSLive -Action $action -Trigger $trigger -Settings $settings -Force | Out-Null
Start-ScheduledTask -TaskName BuilderOSLive
Start-Sleep 8
(Get-ScheduledTask -TaskName BuilderOSLive).State
Get-Content "$env:USERPROFILE\Documents\Hermes\Live\omen.json"
