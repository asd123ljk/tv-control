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
