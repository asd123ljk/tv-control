& {
# Samsung S93C brightness test. Paste into PowerShell on a PC on the home Wi-Fi.
# Finds the TV, pairs once (press Allow on the TV), checks what it supports,
# dims to 5 for 5 seconds, then puts your brightness back.
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
if (-not ('TvTrust2' -as [type])) {
  Add-Type 'using System.Net; public static class TvTrust2 { public static void Enable() { ServicePointManager.ServerCertificateValidationCallback = delegate { return true; }; } }'
}
[TvTrust2]::Enable()
$dir = Join-Path $env:USERPROFILE 'tv-control'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$tokFile = Join-Path $dir 'token.txt'

function Rpc($ip, $method, $params, $tok, $timeout) {
  $p = @{}
  if ($tok) { $p.AccessToken = $tok }
  if ($params) { foreach ($k in $params.Keys) { $p[$k] = $params[$k] } }
  $body = @{ jsonrpc = '2.0'; id = 1; method = $method }
  if ($p.Count) { $body.params = $p }
  $q = @{ Uri = "https://${ip}:1516/"; Method = 'Post'; Body = ($body | ConvertTo-Json -Compress)
          ContentType = 'application/json'; Headers = @{ Accept = 'application/json' }
          TimeoutSec = $timeout; UseBasicParsing = $true; DisableKeepAlive = $true }
  if ($PSVersionTable.PSVersion.Major -ge 6) { $q.SkipCertificateCheck = $true }
  try { return (Invoke-WebRequest @q).Content } catch { return "FAILED: $($_.Exception.Message)" }
}

# 1. Find Samsung TVs (port 8001 = normal Samsung remote, port 1516 = IP Remote)
Write-Host 'Looking for the TV...' -ForegroundColor Cyan
$hits = @{}
$mine = Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' }
foreach ($a in $mine) {
  Write-Host "  This PC: $($a.IPAddress) on $($a.InterfaceAlias)"
  $pre = ($a.IPAddress -split '\.')[0..2] -join '.'
  $probes = foreach ($n in 1..254) { foreach ($port in 8001, 8002, 1516) {
    $c = New-Object Net.Sockets.TcpClient
    [pscustomobject]@{ Ip = "$pre.$n"; Port = $port; C = $c; T = $c.ConnectAsync("$pre.$n", $port) } } }
  Start-Sleep -Milliseconds 3000
  foreach ($x in $probes) {
    if ($x.T.Status -eq 'RanToCompletion') { if (-not $hits[$x.Ip]) { $hits[$x.Ip] = @() }; $hits[$x.Ip] += $x.Port }
    $x.C.Close()
  }
}
$ip = $null
foreach ($h in $hits.Keys) {
  $model = ''
  if ($hits[$h] -contains 8001) { try { $model = (Invoke-RestMethod "http://${h}:8001/api/v2/" -TimeoutSec 3).device.modelName } catch {} }
  Write-Host "  Found $h  model: $model  open ports: $($hits[$h] -join ', ')"
  if ($hits[$h] -contains 1516 -and (-not $ip -or $model -match "S9")) { $ip = $h }
}
if (-not $hits.Count) { Write-Host 'No Samsung TV found on this network. Is the TV on, and is the PC on the same network?' -ForegroundColor Red; return }
if (-not $ip) { Write-Host 'TV found, but IP Remote (port 1516) is closed. Turn the TV fully off and on again, then rerun.' -ForegroundColor Red; return }
Write-Host "Using TV at $ip" -ForegroundColor Green

# 2. Pair once
$tok = if (Test-Path $tokFile) { (Get-Content $tokFile -Raw).Trim() } else { '' }
if (-not $tok) {
  Write-Host '>>> LOOK AT THE TV AND PRESS ALLOW (waiting up to 60 s) <<<' -ForegroundColor Yellow
  $r = Rpc $ip 'createAccessToken' $null $null 60
  try { $tok = ($r | ConvertFrom-Json).result.AccessToken } catch {}
  if (-not $tok) { Write-Host "Pairing failed: $r" -ForegroundColor Red; return }
  Set-Content -Path $tokFile -Value $tok
  Write-Host 'Paired.' -ForegroundColor Green
}

# 3. What does this TV answer to? (read-only)
Write-Host 'Checking what the TV supports...' -ForegroundColor Cyan
foreach ($m in 'powerControl','getTVStates','getVideoStates','backlightControl','brightnessControl','contrastControl','colorToneControl','pictureModeControl','gameModeControl','energySavingControl') {
  Write-Host ("{0,-20} {1}" -f $m, (Rpc $ip $m $null $tok 10))
}

# 4. Brightness test: dim to 5 for 5 seconds, then restore
$orig = $null
try { $orig = ((Rpc $ip 'backlightControl' $null $tok 10) | ConvertFrom-Json).result.backlight } catch {}
if ($null -ne $orig -and "$orig" -match '^\d+$') {
  $orig = [int]$orig
  Write-Host "Brightness now: $orig. Dimming to 5 for 5 seconds..." -ForegroundColor Cyan
  Write-Host (Rpc $ip 'backlightControl' @{ backlight = 5 } $tok 10)
  Start-Sleep -Seconds 5
  Write-Host (Rpc $ip 'backlightControl' @{ backlight = $orig } $tok 10)
  Write-Host "Restored to $orig." -ForegroundColor Green
} else {
  Write-Host 'Could not read brightness, skipped the dimming test.' -ForegroundColor Red
}
Write-Host 'DONE. Send Claude a screenshot of this window.' -ForegroundColor Green
}
