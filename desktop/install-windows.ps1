# MJR Files desktop agent - Windows installer (PowerShell).
#
# What it does:
#   1. Copies mjr_agent.py to %USERPROFILE%\.mjr-agent\
#   2. Writes %USERPROFILE%\.mjr-agent\config.json (asks relay URL +
#      agent token unless a config already exists or env vars are set)
#   3. Registers a Task Scheduler task "MJR Agent" that starts the
#      agent at logon and restarts it on failure, then starts it now.
#
# Usage (from the folder containing this script):
#   powershell -ExecutionPolicy Bypass -File install-windows.ps1
# Non-interactive:
#   $env:MJR_AGENT_RELAY = "wss://relay.example.com/agent"
#   $env:MJR_AGENT_TOKEN = "<agent-token>"
#   $env:MJR_AGENT_NAME  = "PC Rumah"
#   powershell -ExecutionPolicy Bypass -File install-windows.ps1
#
# The token is passed to the agent via the environment, never as a
# command-line argument, and is stored only in config.json.
# Requires Python 3.9+ from python.org (the Microsoft Store stub named
# python.exe that opens the Store does not count; install real Python
# and tick "Add python.exe to PATH").

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$AgentDir = Join-Path $env:USERPROFILE ".mjr-agent"
$TaskName = "MJR Agent"

# Find a real Python: prefer the py launcher, then python on PATH.
$PythonExe = $null
$PythonArgs = @()
$py = Get-Command py -ErrorAction SilentlyContinue
if ($py) {
    $PythonExe = $py.Source
    $PythonArgs = @("-3")
} else {
    $python = Get-Command python -ErrorAction SilentlyContinue
    if ($python -and $python.Source -notlike "*WindowsApps*") {
        $PythonExe = $python.Source
    }
}
if (-not $PythonExe) {
    Write-Host "Python 3 not found. Install it from https://www.python.org/downloads/windows/"
    Write-Host "(tick 'Add python.exe to PATH'), then re-run this installer."
    exit 1
}
& $PythonExe @PythonArgs --version

New-Item -ItemType Directory -Force -Path $AgentDir | Out-Null
Copy-Item (Join-Path $ScriptDir "mjr_agent.py") `
          (Join-Path $AgentDir "mjr_agent.py") -Force

$ConfigPath = Join-Path $AgentDir "config.json"
if ((Test-Path $ConfigPath) -and -not $env:MJR_AGENT_TOKEN) {
    Write-Host "Existing config kept: $ConfigPath"
    Write-Host "(set MJR_AGENT_RELAY + MJR_AGENT_TOKEN to overwrite it)"
} else {
    if (-not $env:MJR_AGENT_RELAY) {
        $env:MJR_AGENT_RELAY = Read-Host "Relay URL (wss://host/agent)"
    }
    if (-not $env:MJR_AGENT_TOKEN) {
        $secure = Read-Host "Agent token" -AsSecureString
        $env:MJR_AGENT_TOKEN = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
            [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
    }
    if (-not $env:MJR_AGENT_NAME) {
        $env:MJR_AGENT_NAME = $env:COMPUTERNAME
    }
    & $PythonExe @PythonArgs (Join-Path $AgentDir "mjr_agent.py") --init
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Remove-Item Env:MJR_AGENT_TOKEN -ErrorAction SilentlyContinue
}

# Scheduled task: run at logon as the current user (no admin needed),
# hidden window, restart on failure. The agent itself also reconnects
# with backoff, so this is only for crashes/reboots.
$AgentPy = Join-Path $AgentDir "mjr_agent.py"
$argLine = ($PythonArgs + @("`"$AgentPy`"")) -join " "
$action = New-ScheduledTaskAction -Execute $PythonExe -Argument $argLine `
    -WorkingDirectory $AgentDir
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries -RestartCount 999 `
    -RestartInterval (New-TimeSpan -Minutes 1) `
    -ExecutionTimeLimit (New-TimeSpan -Seconds 0)
Register-ScheduledTask -TaskName $TaskName -Action $action `
    -Trigger $trigger -Settings $settings -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName

Write-Host ""
Write-Host "Installed and started (Task Scheduler: '$TaskName')."
Write-Host "Audit log:  $AgentDir\audit.log"
Write-Host "Check:      & `"$PythonExe`" $PythonArgs `"$AgentPy`" --check"
Write-Host "Stop:       Stop-ScheduledTask -TaskName '$TaskName'"
Write-Host "Uninstall:  Unregister-ScheduledTask -TaskName '$TaskName' -Confirm:`$false;"
Write-Host "            Remove-Item -Recurse -Force '$AgentDir'"
Write-Host ""
Write-Host "Note: the agent runs in your logon session (not as a Windows"
Write-Host "service), so it is online only while you are logged in. That"
Write-Host "is deliberate: commands then run with your normal user rights."
Write-Host ""
Write-Host "Next: open MJR Files, add the relay URL + APP token (not the"
Write-Host "agent token), and this PC should appear under Devices."
