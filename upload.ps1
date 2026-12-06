# Sends every .mp4 in the "videos" folder next to this script to your TikTok drafts (inbox).
# Needs tokens.json + secrets.env in the same folder. Already-sent files are listed in uploaded.txt.
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
Start-Transcript -Append -Path "$dir\log.txt" | Out-Null
New-Item -ItemType Directory -Force "$dir\videos" | Out-Null
$cfg = @{}; Get-Content "$dir\secrets.env" | ForEach-Object { if ($_ -match '^([^=]+)=(.*)$') { $cfg[$matches[1]] = $matches[2] } }
$tok = Get-Content "$dir\tokens.json" -Raw | ConvertFrom-Json
$API = 'https://open.tiktokapis.com/v2'

# fresh access token from the refresh token
$r = Invoke-RestMethod -Method Post -Uri "$API/oauth/token/" -ContentType 'application/x-www-form-urlencoded' -Body @{
  client_key = $cfg.TIKTOK_CLIENT_KEY; client_secret = $cfg.TIKTOK_CLIENT_SECRET
  grant_type = 'refresh_token'; refresh_token = $tok.refresh_token }
if (-not $r.access_token) { throw "Token refresh failed: $($r | ConvertTo-Json)" }
$r | ConvertTo-Json | Set-Content "$dir\tokens.json"
$H = @{ Authorization = "Bearer $($r.access_token)" }

function Api($path, $body) {
  $d = Invoke-RestMethod -Method Post -Uri "$API$path" -Headers $H -ContentType 'application/json; charset=UTF-8' -Body ($body | ConvertTo-Json -Depth 5)
  if ($d.error.code -and $d.error.code -ne 'ok') { throw "$path : $($d.error.code) $($d.error.message)" }
  return $d.data
}

$videos = Join-Path $dir 'videos'
$log = Join-Path $dir 'uploaded.txt'
$done = @(); if (Test-Path $log) { $done = Get-Content $log }
foreach ($f in Get-ChildItem $videos -Filter *.mp4 | Sort-Object Name) {
  if ($done -contains $f.Name) { continue }
  $size = $f.Length
  $chunk = if ($size -lt 5MB) { $size } else { 10MB }
  $count = [Math]::Max(1, [Math]::Floor($size / $chunk))
  $init = Api '/post/publish/inbox/video/init/' @{ source_info = @{ source = 'FILE_UPLOAD'; video_size = $size; chunk_size = $chunk; total_chunk_count = $count } }
  $fs = [IO.File]::OpenRead($f.FullName)
  try {
    for ($i = 0; $i -lt $count; $i++) {
      $start = [int64]$i * $chunk
      $end = if ($i -eq $count - 1) { $size - 1 } else { $start + $chunk - 1 }
      $buf = New-Object byte[] ($end - $start + 1)
      $fs.Position = $start; [void]$fs.Read($buf, 0, $buf.Length)
      Invoke-WebRequest -UseBasicParsing -Method Put -Uri $init.upload_url -Body $buf -ContentType 'video/mp4' -Headers @{ 'Content-Range' = "bytes $start-$end/$size" } | Out-Null
    }
  } finally { $fs.Close() }
  $status = ''
  for ($k = 0; $k -lt 30; $k++) {
    Start-Sleep 10
    $status = (Api '/post/publish/status/fetch/' @{ publish_id = $init.publish_id }).status
    if ($status -in 'SEND_TO_USER_INBOX', 'PUBLISH_COMPLETE', 'FAILED') { break }
  }
  "$($f.Name) -> $status"
  if ($status -ne 'FAILED') { Add-Content $log $f.Name; New-Item -ItemType Directory -Force "$videos\envoyees" | Out-Null; Move-Item $f.FullName "$videos\envoyees\" -Force }
}
"Fini."
Stop-Transcript | Out-Null
