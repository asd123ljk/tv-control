& {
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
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
ZwiGOQAA
'@
$ms = New-Object IO.MemoryStream(,[Convert]::FromBase64String(($packed -replace '\s', '')))
$gz = New-Object IO.Compression.GZipStream($ms, [IO.Compression.CompressionMode]::Decompress)
$fs = [IO.File]::Create((Join-Path $dir 'tvbridge.py')); $gz.CopyTo($fs); $fs.Close(); $gz.Close()
$cfgFile = Join-Path $dir 'config.json'
if (-not (Test-Path $cfgFile)) {
  do { $d = -join (1..8 | ForEach-Object { Get-Random -Minimum 0 -Maximum 10 }) } while ($d -match '^(\d)\1{7}$' -or $d -in @('12345678', '87654321'))
  $pin = '{0}-{1}-{2}' -f $d.Substring(0, 3), $d.Substring(3, 2), $d.Substring(5, 3)
  $cfg = [ordered]@{ tv_ip = '192.168.1.201'; pincode = $pin; homekit_port = 51826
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
