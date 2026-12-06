@echo off
set D=C:\Users\admin\Downloads\tiktok-upload
powershell -NoProfile -Command "Get-ChildItem C:\Users\admin\Downloads\[0-9][0-9]-*.mp4 | Move-Item -Destination '%D%\videos' -Force"
powershell -NoProfile -ExecutionPolicy Bypass -File "%D%\upload.ps1"
pause
