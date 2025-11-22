param(
  [string] = ".\data\raw\inbox",
  [string[]] = @(),
  [switch],
  [string] = ""
)
Stop = "Stop"
 = Join-Path (Get-Location) "src\harvest_channel_ids.py"
 = @("--inbox", )
foreach ( in ) {  += @("--also", ) }
if () {  += "--move-processed" }
if () {  += @("--out", ) }
python  @opts
