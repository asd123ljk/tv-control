& {
# Samsung S93C brightness test. Paste into PowerShell on a PC on the home Wi-Fi.
# Finds the TV, pairs once (press Allow on the TV), checks what it supports,
# dims to 5 for 5 seconds, then puts your brightness back.
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
if (-not ('TvTrustAll' -as [type])) {
  Add-Type 'using System.Net.Security; using System.Security.Cryptography.X509Certificates; public static class TvTrustAll { public static bool Ok(object s, X509Certificate c, X509Chain ch, SslPolicyErrors e) { return true; } }'
}
[Net.ServicePointManager]::ServerCertificateValidationCallback = [Net.Security.RemoteCertificateValidationCallback][TvTrustAll]::Ok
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

# 1. Find the TV (anything answering on port 1516 on this network)
Write-Host 'Looking for the TV...' -ForegroundColor Cyan
$found = @()
$mine = Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' }
foreach ($a in $mine) {
  $pre = ($a.IPAddress -split '\.')[0..2] -join '.'
  $probes = foreach ($n in 1..254) { $c = New-Object Net.Sockets.TcpClient; [pscustomobject]@{ Ip = "$pre.$n"; C = $c; T = $c.ConnectAsync("$pre.$n", 1516) } }
  Start-Sleep -Milliseconds 2000
  foreach ($x in $probes) { if ($x.T.Status -eq 'RanToCompletion') { $found += $x.Ip }; $x.C.Close() }
}
if (-not $found) { Write-Host 'No TV found. Is it on, and is IP Remote turned on?' -ForegroundColor Red; return }
$ip = $found[0]
$model = ''
try { $model = (Invoke-RestMethod "http://${ip}:8001/api/v2/" -TimeoutSec 3).device.modelName } catch {}
Write-Host "TV found at $ip $model (all matches: $($found -join ', '))" -ForegroundColor Green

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
