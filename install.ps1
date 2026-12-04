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
