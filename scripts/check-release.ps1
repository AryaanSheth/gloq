param(
  [string]$Gleam = 'gleam',
  [ValidateSet('all', 'erlang', 'javascript')]
  [string]$Target = 'all'
)
$ErrorActionPreference = 'Stop'

function Invoke-Gleam {
  param([string[]]$Arguments)
  & $Gleam @Arguments
  if ($LASTEXITCODE -ne 0) { throw "gleam $Arguments failed" }
}

Push-Location (Split-Path -Parent $PSScriptRoot)
try {
  $targets = if ($Target -eq 'all') { @('erlang', 'javascript') } else { @($Target) }
  Invoke-Gleam @('--version')
  Invoke-Gleam @('format', '--check', 'src', 'test')
  $examples = [regex]::Matches((Get-Content README.md -Raw), '```gleam\r?\n([\s\S]*?)\r?\n```')
  $generatedFiles = @()
  try {
    for ($i = 0; $i -lt $examples.Count; $i++) {
      $path = Join-Path $PWD "test/gloq_readme_example_$i.gleam"
      if (Test-Path -LiteralPath $path) { throw "Example path already exists: $path" }
      [IO.File]::WriteAllText($path, $examples[$i].Groups[1].Value)
      $generatedFiles += $path
    }
    foreach ($selectedTarget in $targets) {
      Invoke-Gleam @('check', '--target', $selectedTarget)
    }
  } finally {
    foreach ($path in $generatedFiles) { Remove-Item -LiteralPath $path }
  }
  foreach ($selectedTarget in $targets) {
    Invoke-Gleam @('test', '--target', $selectedTarget)
    Invoke-Gleam @('docs', 'build', '--target', $selectedTarget)
  }
  if ($Target -eq 'javascript') {
    Write-Host 'Skipped Erlang checks and Hex tarball export. Full release verification still requires OTP 27 or newer.'
  } else {
    Invoke-Gleam @('export', 'hex-tarball')
  }
} finally {
  Pop-Location
}
