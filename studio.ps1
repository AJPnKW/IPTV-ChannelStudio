Stop = "Stop"
 = Join-Path (Get-Location) "src\ChannelStudio.pyw"
 = ".\.venv\Scripts\pythonw.exe"
if (Test-Path ) {
  &  
} else {
  Write-Host "[i] pythonw not found, using console python"
  python 
}
