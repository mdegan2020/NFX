# Build and exercise the standalone native reader. No MATLAB installation required.
param(
    [Parameter(Mandatory = $true)][string]$CompilerRoot,
    [string]$CMake = '',
    [switch]$Sanitize
)
$ErrorActionPreference = 'Stop'
# MATLAB may inherit a PowerShell Core module path. Use Windows PowerShell's
# own built-in utility module when running this script through system().
$env:PSModulePath = "$PSHOME\Modules;$env:PSModulePath"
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
# Build only from the pinned upstream release. Recheck cached and offline copies.
$version = '3.2.2'
$name = "libjpeg-turbo-$version"
$jpeg = Join-Path $root 'artifacts\libjpeg-turbo'
$archive = Join-Path $jpeg "$name.tar.gz"
if (-not (Test-Path -LiteralPath $archive)) {
    New-Item -ItemType Directory -Force -Path $jpeg | Out-Null
    $uri = "https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/$version/$name.tar.gz"
    Invoke-WebRequest -UseBasicParsing -Uri $uri -OutFile $archive
}
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $archive).Hash -ne
    '6d47c2b56790451c118a7a5d6a905c7a0f0ca51ba7adeaf5321f576d95ed385a') {
    throw "Wrong SHA-256 for $archive"
}
& tar.exe -xf $archive -C $jpeg
if ($LASTEXITCODE -ne 0) { throw 'Cannot extract libjpeg-turbo.' }
$turbo = Join-Path $jpeg 'turbo'
$src = Join-Path $jpeg $name
& $CMake -S $src -B $turbo -G 'Visual Studio 17 2022' -A x64 `
    "-DCMAKE_GENERATOR_INSTANCE=$CompilerRoot" -DWITH_CRT_DLL=ON -DENABLE_SHARED=OFF `
    -DWITH_TOOLS=OFF -DWITH_TESTS=OFF -DWITH_SIMD=OFF -DWITH_TURBOJPEG=ON
if ($LASTEXITCODE -ne 0) { throw 'Cannot configure libjpeg-turbo.' }
& $CMake --build $turbo --config Release --target turbojpeg-static --parallel 2
if ($LASTEXITCODE -ne 0) { throw 'Cannot build libjpeg-turbo.' }
$turboLib = Join-Path $turbo 'Release\turbojpeg-static.lib'
& (Join-Path $PSScriptRoot 'buildOpenJPEG.ps1') -CompilerRoot $CompilerRoot -CMake $CMake
if ($LASTEXITCODE -ne 0) { throw 'Cannot build OpenJPEG.' }
$openjpeg = Join-Path $root 'artifacts\openjpeg'
$static = Join-Path $openjpeg 'static-msvc2022'
& $CMake -S (Join-Path $root 'native') -B $build -G 'Visual Studio 17 2022' -A x64 `
    "-DCMAKE_GENERATOR_INSTANCE=$CompilerRoot" -DBUILD_TESTING=ON "-DNFX_SANITIZE=$($Sanitize.IsPresent)" `
    "-DOPENJPEG_INCLUDE_DIR:PATH=$openjpeg\openjpeg-2.5.4\src\lib\openjp2" `
    "-DOPENJPEG_CONFIG_DIR:PATH=$static\src\lib\openjp2" `
    "-DOPENJPEG_LIBRARY:FILEPATH=$static\bin\Release\openjp2.lib" `
    "-DTURBOJPEG_INCLUDE_DIR:PATH=$src\src" "-DTURBOJPEG_LIBRARY:FILEPATH=$turboLib"
if ($LASTEXITCODE -ne 0) { throw 'CMake configuration failed.' }
& $CMake --build $build --config Release --parallel 2
if ($LASTEXITCODE -ne 0) { throw 'Native reader build failed.' }
& $ctest --test-dir $build -C Release --output-on-failure
if ($LASTEXITCODE -ne 0) { throw 'Native reader tests failed.' }
