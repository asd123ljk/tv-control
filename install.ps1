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
7AkCkqogcJRYKREb/BtgNy9eUjoAAA==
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
