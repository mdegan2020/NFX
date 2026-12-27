# Local coverage for the portable metadata implementation on Windows.
# Build web/dist first. Requires Visual Studio 2022 with Code Coverage.
[CmdletBinding()]
param(
    [string] $CompilerRoot,
    [string] $CMake = 'cmake'
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$collectorPath = 'Common7\IDE\Extensions\Microsoft\CodeCoverage.Console\Microsoft.CodeCoverage.Console.exe'
if (-not $CompilerRoot) {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    $CompilerRoot = & $vswhere -version '[17.0,18.0)' -products '*' -sort `
        -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath |
        Where-Object { Test-Path -LiteralPath (Join-Path $_ $collectorPath) } |
        Select-Object -First 1
    if (-not $CompilerRoot) { throw 'Specify -CompilerRoot for Visual Studio 2022 with C++ and Code Coverage.' }
}
$collector = Join-Path $CompilerRoot $collectorPath
if (-not (Test-Path -LiteralPath $collector)) { throw 'Visual Studio Code Coverage is required.' }
$build = Join-Path $root 'artifacts/nfxw/coverage'
$output = Join-Path $root 'web/tests/output'
$folder = Join-Path $root 'web/coverage'
New-Item -ItemType Directory -Path $folder -Force | Out-Null
Push-Location $root
try {
    & $CMake -S native/metadata -B $build -G 'Visual Studio 17 2022' -A x64 `
        "-DCMAKE_GENERATOR_INSTANCE=$CompilerRoot" -DBUILD_TESTING=ON -DNFX_METADATA_COVERAGE=ON
    if ($LASTEXITCODE) { throw 'Configuration failed' }
    & $CMake --build $build --config Release --parallel 2
    if ($LASTEXITCODE) { throw 'Build failed' }

    node web/tests/differential.js --emit
    if ($LASTEXITCODE) { throw 'Could not create vectors' }
    $suite = Join-Path $build 'Release/metadata_tests.exe'
    $replay = Join-Path $build 'Release/metadata_replay.exe'
    $unit = Join-Path $folder 'metadata_tests.coverage'
    $diff = Join-Path $folder 'metadata_replay.coverage'
    $report = Join-Path $folder 'cobertura.xml'
    & $collector collect -o $unit -if $suite $suite
    if ($LASTEXITCODE) { throw 'Standalone coverage failed' }
    & $collector collect -o $diff -if $replay $replay `
        (Join-Path $output 'replay.bin') (Join-Path $output 'replay.jsonl')
    if ($LASTEXITCODE) { throw 'Replay coverage failed' }
    node web/tests/differential.js --compare
    if ($LASTEXITCODE) { throw 'Native and WASM results differ' }
    & $collector merge -f cobertura -o $report $unit $diff
    if ($LASTEXITCODE) { throw 'Cannot merge coverage reports' }

    # Combine identical product lines across both executables. Exclude
    # library headers outside native/metadata, tests and the WASM glue.
    [xml]$xml = Get-Content -Raw -LiteralPath $report
    $hits = @{}
    foreach ($entry in $xml.SelectNodes('//class')) {
        $path = $entry.filename.Replace('\', '/')
        if ($path -notmatch '(?:^|/)native/metadata/((?:src|include)/.*\.(?:hpp|cpp))$') { continue }
        $name = $Matches[1]
        foreach ($line in $entry.SelectNodes('lines/line')) {
            $key = "$name#$($line.number)"
            $hits[$key] = [Math]::Max([int]$hits[$key], [int]$line.hits)
        }
    }
    if (-not $hits.Count) { throw 'No production lines in the native report' }
    $covered = @($hits.Values | Where-Object { $_ -gt 0 }).Count
    Write-Output ('Metadata C++ coverage {0}/{1} ({2:P2})' -f $covered, $hits.Count, ($covered / $hits.Count))

    node --experimental-test-coverage --test-coverage-include=web/dist/index.js `
        --test --test-reporter=spec 'web/tests/*.test.js' |
        Tee-Object -FilePath (Join-Path $folder 'javascript.txt')
    if ($LASTEXITCODE) { throw 'JavaScript coverage failed' }
} finally {
    Pop-Location
}
