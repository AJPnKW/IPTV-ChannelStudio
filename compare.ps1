param(
  [string],
  [string[]] = @(),
  [switch],
  [int] = -1
)
Stop = "Stop"
 = Join-Path (Get-Location) "src\epg_compare.py"
 = @("--m3u", )
foreach ( in ) {  += @("--epg", ) }
if () {  += "--filtered-xmltv" }
if ( -ge 0) {  += @("--fuzzy", ) }
python  @opts
