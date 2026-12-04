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
H4sIAAAAAAAC/61b73PbNtL+rr8Cx4ynZE9mpeSctn6rzps6TuI7x87YunRuPB4OTUESI4rkkZQcXcb/+/ssfpAASSl5r/WHSAIW
i8VisftgsXEcp9o+FPFswU9ZvqlKVi05uw3X5SZdsOnH70qG3sWySnlZsjitMvYqzxPO3mVr7g8GN5uUmsWohzBaLYpsk85YJls+
nPnsdpk9lmyTE1UzlIUlC1lCnFkUJgmfDZzpR/ZbPZfjsyk4CAoIkfMi4mkVLjhbh3mJCSAJTSFEzB5TNjo+GbESvPjpYMDwdyWY
MzY+wj/Hv4KSjUTH63hNH89HTcdY9lxlxTpM2I9Gz4sT0fM+/EysRkbPiRwz3RRpDF1VWlqWzecsTMqMrXkI7Ug5XJreg8Z+X4YV
iys2yzh0u8PXkifzU/D6vtZ7GW65pXgsn+VxVG0KrD+bcebevr4Zsnf0zyLETvi+57Pfl1zoXcr1kZWPcRUtwYmGDKWEfMsTtss2
LAlLqH6ZlZzF2AvsTMxnTGk15Y9ykGCFpSQ83NIqaTIpQYrGLF1AsE+bNXYEI+ebJDGk9sWaLuZiumgZgthcE4Rbqi1kBV9nFUSE
XsJZlgszhJpgJBhbSKlrdmoMpFYLFPY22xR6G1Kh8SVGloJlWYUFWIKh2Atswps4gVpcGJ40XvCaZ8mMF94pi7J0Hi/8T2WWQmfZ
iqd+9bnCV3VO/CRbDAf1LzCvsB9STtKpENYbsjCKsMys2GkSw/rzMCZpYQ+O4wwG8TrPCkhcVbkfYR/SSjeRFPo75l1gUOunD8XO
El6Uuj2rv5VZtOI1q7JM6q+7mqZaFjycGWyreM0H8yJbsxmkpl9M9ejfA9md75Zh7ter1FSvdMOQTjM01EsdzIp4C9tpD3otms0h
2A4oVdGdvZqev72++VdwefH23fS3f17+Nhi8O785ZxMs28/DaunP4iKFkbr6d/hQ0qcbBHNsehB43mD6MfhwfTPFoPHJ+OXgw/Xl
ZXB7fnZ99foWbS8Gg9fnb17983IaoOnNxVu0fRHnAK4yiHPnlDnjn5/745c/+WP/+WjsyFPi5HEa4WRQ/+jF+PhvJ8fjk7/pziW2
fRVXAS0DFCfjn56/VF3CYEo0fnGE5eLbaMicWbzGtzF9TYVfwq8XJ/i1Dj8Th9GTGi8GBcLcBROehg9wqPg+LTY4VI6wfxLr+YvT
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
qf8kNQ00AAA=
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
