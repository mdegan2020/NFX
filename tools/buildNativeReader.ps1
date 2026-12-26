# Build and exercise the standalone native reader. No MATLAB installation required.
param(
    [Parameter(Mandatory = $true)][string]$CompilerRoot,
    [string]$CMake = '',
    [switch]$Sanitize
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if ($CMake -eq '') {
    $CMake = Join-Path $CompilerRoot 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
    if (-not (Test-Path -LiteralPath $CMake)) {
        $CMake = (Get-Command cmake.exe -ErrorAction Stop).Source
    }
}
$CMake = (Resolve-Path -LiteralPath $CMake).Path
$ctest = Join-Path (Split-Path -Parent $CMake) 'ctest.exe'
$build = Join-Path $root 'artifacts\native\msvc2022'
if ($Sanitize) {
    $build = Join-Path $root 'artifacts\native\asan'
    $version = Get-Content -LiteralPath (Join-Path $CompilerRoot 'VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt')
    $tools = Join-Path $CompilerRoot "VC\Tools\MSVC\$($version.Trim())\bin\Hostx64\x64"
    $env:Path = "$tools;$env:Path"
}
& $CMake -S (Join-Path $root 'native') -B $build -G 'Visual Studio 17 2022' -A x64 `
    "-DCMAKE_GENERATOR_INSTANCE=$CompilerRoot" -DBUILD_TESTING=ON "-DNFX_SANITIZE=$($Sanitize.IsPresent)"
if ($LASTEXITCODE -ne 0) { throw 'CMake configuration failed.' }
& $CMake --build $build --config Release --parallel 2
if ($LASTEXITCODE -ne 0) { throw 'Native reader build failed.' }
& $ctest --test-dir $build -C Release --output-on-failure
if ($LASTEXITCODE -ne 0) { throw 'Native reader tests failed.' }
