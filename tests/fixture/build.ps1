# The Windows build command of ship's own release dry run: as build.sh, leaving the program
# in dist\bin\ship-fixture.exe for the entry's msi, nsis, and archive fields.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-Checked {
    param([Parameter(Mandatory)][string]$Program, [string[]]$Arguments = @())
    Write-Output "+ $Program $($Arguments -join ' ')"
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program exited with $LASTEXITCODE" }
}

if (-not $env:SHIP_VERSION -or -not (Test-Path $env:SHIP_OUTPUT_DIR)) { throw "SHIP_* isn't set" }
if ($env:FIXTURE_PLATFORM -ne "platform $env:SHIP_PLATFORM") { throw "env wasn't expanded: '$env:FIXTURE_PLATFORM'" }
if (-not (Select-String -Quiet -SimpleMatch "version = `"$env:SHIP_VERSION`"" tests/fixture/crate/Cargo.toml)) {
    throw "Cargo.toml doesn't hold $env:SHIP_VERSION"
}

Invoke-Checked wasm-bindgen @('--version')
Invoke-Checked pnpm @('-C', 'tests/fixture/ui', 'build')
$target = $env:FIXTURE_TARGET
Invoke-Checked cargo @('build', '--release', '--locked', '--manifest-path', 'tests/fixture/crate/Cargo.toml', '--target', $target)
New-Item -ItemType Directory -Force dist\bin | Out-Null
Copy-Item "tests/fixture/crate/target/$target/release/ship-fixture.exe" dist\bin\ship-fixture.exe
$said = & .\dist\bin\ship-fixture.exe
if ($said -ne "ship-fixture $env:SHIP_VERSION") { throw "the program says '$said'" }
