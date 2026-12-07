<# Maintain the managed aliases include and default identity in the user's SSH config. #>
[CmdletBinding()]
param(
  [string]$SshDirectory = (Join-Path $HOME '.ssh'),
  [switch]$Check
)

$ErrorActionPreference = 'Stop'
$configPath = Join-Path $SshDirectory 'config'
$current = if (Test-Path -LiteralPath $configPath -PathType Leaf) {
  [IO.File]::ReadAllText($configPath)
} else { '' }
$newline = if ($current.Contains("`r`n") -or -not $current.Contains("`n")) { "`r`n" } else { "`n" }

# Use the same markers as skinny setup so existing PCs get only one block.
$begin = '# BEGIN AI-DEVOPS RUNNER DEFAULT KEY'
$end = '# END AI-DEVOPS RUNNER DEFAULT KEY'
$includePattern = '(?im)^(?:[ \t]*#\s*ai-devops managed host aliases[^\r\n]*\r?\n)?[ \t]*Include[ \t]+ai-devops\.conf[ \t]*\r?(?:\n|$)'
$blockPattern = "(?ms)^$begin[ \t]*\r?\n.*?^$end[ \t]*\r?(?:\n|$)"
$userConfig = ($current -replace $includePattern, '' -creplace $blockPattern, '').Trim("`r", "`n")

# IdentityFile entries accumulate. Put the catch-all after the user's entries
# so any identities configured for specific hosts are offered first.
$parts = @('Include ai-devops.conf')
if ($userConfig) { $parts += $userConfig }
$parts += (@($begin, 'Host *', '  IdentityFile ~/.ssh/916-alien', $end) -join $newline)
$desired = ($parts -join ($newline + $newline)) + $newline

if ($Check) {
  return ($current -ceq $desired -and
    (Test-Path -LiteralPath (Join-Path $SshDirectory 'ai-devops.conf') -PathType Leaf) -and
    (Test-Path -LiteralPath (Join-Path $SshDirectory '916-alien') -PathType Leaf))
}

if ($current -cne $desired) {
  . (Join-Path $PSScriptRoot 'windows-private-file.ps1')
  Set-AiDevOpsPrivateFileAtomic -Path $configPath -Bytes ([Text.Encoding]::UTF8.GetBytes($desired))
}
