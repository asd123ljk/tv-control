"""Builds install.ps1: one paste that installs tvbridge on the Windows PC.

Run: python3 build_installer.py   (re-run after changing tvbridge.py)
"""

import base64
import gzip
import os

HERE = os.path.dirname(os.path.abspath(__file__))

TEMPLATE = r"""& {
# TV Control installer. Paste into PowerShell opened with "Run as administrator".
$me = [Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$me).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Write-Host 'Please open PowerShell with right-click > Run as administrator, then paste again.' -ForegroundColor Red; return }
$dir = Join-Path $env:USERPROFILE 'tv-control'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
if (-not (Test-Path (Join-Path $dir 'token.txt'))) { Write-Host 'No TV pairing found. Run the TV test first.' -ForegroundColor Red; return }

# 1. Python 3.10+
Write-Host '1/5 Checking Python...' -ForegroundColor Cyan
function Get-Py {
  foreach ($cmd in @('py', 'python')) {
    try {
      $exe = & $cmd -3 -c "import sys; print(sys.executable if sys.version_info >= (3, 10) else '')" 2>$null
      if (-not $exe) { $exe = & $cmd -c "import sys; print(sys.executable if sys.version_info >= (3, 10) else '')" 2>$null }
      if ($exe -and (Test-Path $exe)) { return $exe.Trim() }
    } catch {}
  }
  foreach ($p in @("$env:ProgramFiles\Python312\python.exe", "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe")) { if (Test-Path $p) { return $p } }
  return $null
}
$py = Get-Py
if (-not $py) {
  Write-Host '    Installing Python 3.12 (one time, about a minute)...'
  winget install -e --id Python.Python.3.12 --scope machine --silent --accept-package-agreements --accept-source-agreements | Out-Null
  $py = Get-Py
}
if (-not $py) { Write-Host 'Python install failed. Send Claude a screenshot.' -ForegroundColor Red; return }
$pyw = Join-Path (Split-Path $py) 'pythonw.exe'
Write-Host "    Using $py"

# 2. HomeKit library
Write-Host '2/5 Installing the Apple Home library...' -ForegroundColor Cyan
& $py -m pip install --upgrade --quiet --disable-pip-version-check HAP-python 2>&1 | Out-Null
& $py -c "import pyhap" 2>$null
if ($LASTEXITCODE -ne 0) { Write-Host 'Library install failed. Send Claude a screenshot.' -ForegroundColor Red; return }

# 3. Program and settings
Write-Host '3/5 Writing the program...' -ForegroundColor Cyan
Stop-ScheduledTask -TaskName 'TV Control' -ErrorAction SilentlyContinue
Get-CimInstance Win32_Process -Filter "Name like 'python%'" | Where-Object { $_.CommandLine -like '*tvbridge.py*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
$packed = @'
__CODE__
'@
$ms = New-Object IO.MemoryStream(,[Convert]::FromBase64String(($packed -replace '\s', '')))
$gz = New-Object IO.Compression.GZipStream($ms, [IO.Compression.CompressionMode]::Decompress)
$fs = [IO.File]::Create((Join-Path $dir 'tvbridge.py')); $gz.CopyTo($fs); $fs.Close(); $gz.Close()
$cfgFile = Join-Path $dir 'config.json'
if (-not (Test-Path $cfgFile)) {
  do { $d = -join (1..8 | ForEach-Object { Get-Random -Minimum 0 -Maximum 10 }) } while ($d -match '^(\d)\1{7}$' -or $d -in @('12345678', '87654321'))
  $pin = '{0}-{1}-{2}' -f $d.Substring(0, 3), $d.Substring(3, 2), $d.Substring(5, 3)
  $cfg = [ordered]@{ tv_ip = '__TVIP__'; pincode = $pin; homekit_port = 51826
    levels = [ordered]@{ night = 0; dim = 10; normal = 35; max = 50 }
    night_hours = [ordered]@{ enabled = $true; start = '23:00'; end = '07:00' } }
  Set-Content -Path $cfgFile -Value ($cfg | ConvertTo-Json) -Encoding ASCII
}
$pin = (Get-Content $cfgFile -Raw | ConvertFrom-Json).pincode

# 4. Firewall: only devices on the home network may reach it
Write-Host '4/5 Firewall (home network only)...' -ForegroundColor Cyan
Get-NetFirewallRule -DisplayName 'TV Control*' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName 'TV Control (Apple Home)' -Direction Inbound -Protocol TCP -LocalPort 51826 -RemoteAddress LocalSubnet -Action Allow | Out-Null
New-NetFirewallRule -DisplayName 'TV Control (discovery)' -Direction Inbound -Protocol UDP -LocalPort 5353 -RemoteAddress LocalSubnet -Action Allow | Out-Null

# 5. Start with Windows, restart if it ever stops
Write-Host '5/5 Starting it, and setting it to start with Windows...' -ForegroundColor Cyan
$act = New-ScheduledTaskAction -Execute $pyw -Argument ('"' + (Join-Path $dir 'tvbridge.py') + '"') -WorkingDirectory $dir
$trg = New-ScheduledTaskTrigger -AtLogOn -User $me.Name
$set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)
$pri = New-ScheduledTaskPrincipal -UserId $me.Name -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName 'TV Control' -Action $act -Trigger $trg -Settings $set -Principal $pri -Force | Out-Null
Start-ScheduledTask -TaskName 'TV Control'
Start-Sleep -Seconds 8
$logFile = Join-Path $dir 'tvbridge.log'
if (Test-Path $logFile) { Get-Content $logFile -Tail 6 }
$running = Get-CimInstance Win32_Process -Filter "Name like 'python%'" | Where-Object { $_.CommandLine -like '*tvbridge.py*' }
if ($running) {
  Write-Host ''
  Write-Host 'RUNNING. Now on your iPhone: Home > + > Add Accessory > More options > TV Control' -ForegroundColor Green
  Write-Host "Pairing code: $pin" -ForegroundColor Yellow
} else {
  Write-Host 'It did not start. Send Claude a screenshot of this window.' -ForegroundColor Red
}
}
"""


def main():
    with open(os.path.join(HERE, "tvbridge.py")) as f:
        code = f.read().rstrip("\n")
    assert "'@" not in code and code.isascii()
    packed = base64.b64encode(gzip.compress(code.encode() + b"\n", mtime=0)).decode()
    packed = "\n".join(packed[i:i + 100] for i in range(0, len(packed), 100))
    out = TEMPLATE.replace("__CODE__", packed).replace("__TVIP__", "192.168.1.201")
    with open(os.path.join(HERE, "install.ps1"), "w", newline="\n") as f:
        f.write(out)
    print("wrote install.ps1,", len(out.splitlines()), "lines")


if __name__ == "__main__":
    main()
