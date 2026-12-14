# Sets environment variables for the job's later steps from a JSON object of NAME: value.
# ${NAME} in a value is replaced with that variable's value in this step's environment (empty
# when unset), so values can be built from SHIP_* variables or others; nothing else is
# expanded. Env: VARIABLES (JSON, or empty or null for none), GITHUB_ENV.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$json = "$env:VARIABLES".Trim()
if (-not $json -or $json -eq 'null') { exit 0 }
$map = $json | ConvertFrom-Json
if ($map -isnot [System.Management.Automation.PSCustomObject]) {
    Write-Output "::error::env must be a JSON object of NAME: value."
    exit 1
}

$lines = [System.Collections.Generic.List[string]]::new()
foreach ($property in $map.PSObject.Properties) {
    $name = $property.Name
    if ($name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
        Write-Output "::error::$name isn't a valid environment variable name."
        exit 1
    }
    $value = $property.Value
    if ($null -eq $value) { $value = '' }
    elseif ($value -is [bool]) { $value = "$value".ToLowerInvariant() }
    elseif ($value -isnot [string] -and $value -isnot [ValueType]) {
        Write-Output "::error::env's $name must be a string, number, or boolean."
        exit 1
    }
    $value = [regex]::Replace([string]$value, '\$\{([A-Za-z_][A-Za-z0-9_]*)\}', {
            param($match)
            $found = [Environment]::GetEnvironmentVariable($match.Groups[1].Value)
            if ($null -eq $found) { '' } else { $found }
        })
    $delimiter = "ship_$([guid]::NewGuid().ToString('N'))"
    $lines.Add("$name<<$delimiter")
    $lines.Add($value)
    $lines.Add($delimiter)
    Write-Output "Set $name."
}
# GitHub reads the file as UTF-8 with \n line ends; Add-Content would follow the platform.
[System.IO.File]::AppendAllText($env:GITHUB_ENV, (($lines -join "`n") + "`n"))
