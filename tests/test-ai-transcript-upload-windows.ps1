# Offline Windows suite for bin/ai-transcript-upload.ps1: a locked file must never
# cost the copy already in Dropbox. Synthetic fixtures only.
$ErrorActionPreference = 'Stop'
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
  Write-Host 'SKIP: transcript upload lock tests require Windows file sharing rules.'
  exit 0
}
$tool = Join-Path $PSScriptRoot '..\bin\ai-transcript-upload.ps1'
$exe = (Get-Process -Id $PID).Path
$work = Join-Path ([System.IO.Path]::GetTempPath()) ('ai-tu-' + [guid]::NewGuid().ToString('N'))
$src = Join-Path $work 'src'; $db = Join-Path $work 'db'
$dest = Join-Path $db 'ai\chat_transcripts\h\claude\projects\s.jsonl'
$oldLad = $env:LOCALAPPDATA
function Assert([string]$name, [bool]$ok) { if (-not $ok) { throw "FAIL: $name" }; "ok   $name" }
function Set-Source([string]$text, [int]$hours) {
  $f = Join-Path $src 's.jsonl'; [System.IO.File]::WriteAllText($f, $text)
  (Get-Item -LiteralPath $f).LastWriteTimeUtc = [DateTime]::UtcNow.AddHours(-$hours)
}
function Invoke-Upload {
  & $exe -NoProfile -ExecutionPolicy Bypass -File $tool -DropboxRoot $db -HostName h -Map "$src=claude/projects" | Out-Null
  return $LASTEXITCODE
}
$lock = $null
try {
  New-Item -ItemType Directory -Force -Path $src, (Join-Path $db 'ai\chat_transcripts') | Out-Null
  $env:LOCALAPPDATA = Join-Path $work 'lad'
  Set-Source 'one' 5
  Assert 'first copy' ((Invoke-Upload) -eq 0 -and [System.IO.File]::ReadAllText($dest) -eq 'one')
  Set-Source 'two-two' 4
  Assert 'replaces an existing copy' ((Invoke-Upload) -eq 0 -and [System.IO.File]::ReadAllText($dest) -eq 'two-two')

  # A reader that allows deletion: delete-then-rename would lose the copy here.
  Set-Source 'three-three' 3
  $lock = New-Object System.IO.FileStream $dest, 'Open', 'Read', ([System.IO.FileShare]'ReadWrite, Delete')
  $rc = Invoke-Upload
  $lock.Dispose(); $lock = $null
  Assert 'copy survives a reader that allows deletion' (Test-Path -LiteralPath $dest)
  $want = if ($rc -eq 0) { 'three-three' } else { 'two-two' }
  Assert 'copy is whole, old or new' ([System.IO.File]::ReadAllText($dest) -eq $want)

  # The incoming file is the one Dropbox locks (4837, 2026-12-18): hold it open during the
  # script's own replace step.
  $ast = [System.Management.Automation.Language.Parser]::ParseFile($tool, [ref]$null, [ref]$null)
  $fn = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Move-IntoPlace' }, $true)
  Assert 'replace step exists' ($null -ne $fn)
  . ([scriptblock]::Create($fn.Extent.Text))
  $part = Join-Path $work 'part.jsonl'; $kept = Join-Path $work 'kept.jsonl'
  [System.IO.File]::WriteAllText($part, 'new'); [System.IO.File]::WriteAllText($kept, 'old')
  $lock = New-Object System.IO.FileStream $part, 'Open', 'Read', 'Read'
  $threw = $false; try { Move-IntoPlace $part $kept } catch { $threw = $true }
  $lock.Dispose(); $lock = $null
  Assert 'a locked incoming file is refused' $threw
  Assert 'a locked incoming file keeps the old copy' ([System.IO.File]::ReadAllText($kept) -eq 'old')
  Move-IntoPlace $part $kept
  Assert 'it lands once the lock is gone' ([System.IO.File]::ReadAllText($kept) -eq 'new' -and -not (Test-Path -LiteralPath $part))

  # A reader that blocks everything: the run reports the error and the next one recovers.
  Set-Source 'four-four-four' 2
  $before = [System.IO.File]::ReadAllText($dest)
  $lock = New-Object System.IO.FileStream $dest, 'Open', 'Read', 'Read'
  $rc = Invoke-Upload
  $lock.Dispose(); $lock = $null
  Assert 'a refused replacement is reported' ($rc -eq 1)
  Assert 'a refused replacement keeps the old copy' ([System.IO.File]::ReadAllText($dest) -eq $before)
  Assert 'the next run recovers' ((Invoke-Upload) -eq 0 -and [System.IO.File]::ReadAllText($dest) -eq 'four-four-four')
  'PASS: ai-transcript-upload-windows'
} finally {
  if ($lock) { $lock.Dispose() }
  $env:LOCALAPPDATA = $oldLad
  Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
