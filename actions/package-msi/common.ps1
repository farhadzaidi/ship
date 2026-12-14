# Shared by package-msi, package-nsis, and sign-windows. Dot-sourced, not run.

function Fail([string] $Message) {
    Write-Output "::error::$Message"
    exit 1
}

# A list input, separated by spaces, commas, or newlines.
function Split-List([string] $Text) {
    @("$Text" -split '[\s,]+' | Where-Object { $_ })
}

# x64, arm64, or x86: the given one, or this machine's.
function Get-WindowsArch([string] $Arch) {
    if (-not $Arch) {
        $Arch = switch ($env:RUNNER_ARCH) {
            'ARM64' { 'arm64' }
            'X86' { 'x86' }
            'X64' { 'x64' }
            default {
                switch ([Runtime.InteropServices.RuntimeInformation]::OSArchitecture) {
                    'Arm64' { 'arm64' } 'X86' { 'x86' } default { 'x64' }
                }
            }
        }
    }
    if ($Arch -notin @('x64', 'arm64', 'x86')) { Fail "arch is '$Arch'; use x64, arm64, or x86." }
    $Arch
}

# The version's MAJOR.MINOR.PATCH, without a pre-release suffix.
function Get-VersionNumbers([string] $Version) {
    if ($Version -notmatch '^(\d+\.\d+\.\d+)') { Fail "'$Version' isn't a version like 1.2.3." }
    $Matches[1]
}

function Get-OutputName([string] $Pattern, [string] $Default, [string] $Name, [string] $Arch, [string] $Extension) {
    if (-not $Pattern) { $Pattern = $Default }
    $result = $Pattern.Replace('{name}', $Name).Replace('{version}', $env:VERSION).Replace('{arch}', $Arch)
    if (-not $result.EndsWith($Extension)) { $result += $Extension }
    $result
}

# ${NAME} replaced with the environment variable (empty when unset).
function Expand-Variables([string] $Value) {
    [regex]::Replace($Value, '\$\{([A-Za-z_][A-Za-z0-9_]*)\}', {
            param($match)
            $found = [Environment]::GetEnvironmentVariable($match.Groups[1].Value)
            if ($null -eq $found) { '' } else { $found }
        })
}

# Defines from NAME=value lines or a JSON object, values expanded; powershell-encoded:<file>
# becomes the file as PowerShell's -EncodedCommand takes it.
function Get-Defines([string] $Text) {
    $text = "$Text".Trim()
    $pairs = [System.Collections.Generic.List[object]]::new()
    if (-not $text -or $text -eq 'null') { return $pairs }
    # A JSON string, as toJSON gives for lines written as one string.
    if ($text.StartsWith('"')) { $text = ([string]($text | ConvertFrom-Json)).Trim() }
    if ($text.StartsWith('{')) {
        $map = $text | ConvertFrom-Json
        foreach ($property in $map.PSObject.Properties) {
            $value = $property.Value
            if ($null -eq $value) { $value = '' }
            elseif ($value -is [bool]) { $value = "$value".ToLowerInvariant() }
            $pairs.Add([pscustomobject]@{ Name = $property.Name; Value = [string]$value })
        }
    } else {
        foreach ($line in ($text -split "`r?`n")) {
            if (-not $line.Trim()) { continue }
            $at = $line.IndexOf('=')
            if ($at -lt 1) { Fail "The define '$line' isn't NAME=value." }
            $pairs.Add([pscustomobject]@{ Name = $line.Substring(0, $at).Trim(); Value = $line.Substring($at + 1) })
        }
    }
    foreach ($pair in $pairs) {
        if ($pair.Name -notmatch '^[A-Za-z_][A-Za-z0-9_.]*$') { Fail "'$($pair.Name)' isn't a valid define name." }
        $value = Expand-Variables $pair.Value
        if ($value.StartsWith('powershell-encoded:')) {
            $file = $value.Substring('powershell-encoded:'.Length)
            if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { Fail "There's no $file for the define $($pair.Name)." }
            $value = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes((Get-Content -Raw -LiteralPath $file)))
        }
        $pair.Value = $value
    }
    $pairs
}

function Write-Outputs([hashtable] $Values) {
    if (-not $env:GITHUB_OUTPUT) { return }
    $lines = foreach ($key in $Values.Keys) { "$key=$($Values[$key])" }
    [IO.File]::AppendAllText($env:GITHUB_OUTPUT, (($lines -join "`n") + "`n"))
}
