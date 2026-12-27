# Build and exercise the standalone native reader. No MATLAB installation required.
param(
    [Parameter(Mandatory = $true)][string]$CompilerRoot,
    [string]$CMake = '',
    [switch]$Sanitize,
    [switch]$Coverage
)
$ErrorActionPreference = 'Stop'
# MATLAB may inherit a PowerShell Core module path. Use Windows PowerShell's
# own built-in utility module when running this script through system().
$env:PSModulePath = "$PSHOME\Modules;$env:PSModulePath"
$root = Split-Path -Parent $PSScriptRoot

function Get-NfxCoverageSources {
    # Store portable relative paths. Local CMake and diagnostic files stay out.
    $native = Join-Path $root 'native'
    $files = @(Get-Item -LiteralPath (Join-Path $native 'CMakeLists.txt'))
    foreach ($name in @('include', 'src', 'tests')) {
        $files += Get-ChildItem -LiteralPath (Join-Path $native $name) -File -Recurse |
            Where-Object { $_.Extension -in @('.hpp', '.cpp') }
    }
    foreach ($file in ($files | Sort-Object FullName)) {
        [ordered]@{
            path = $file.FullName.Substring($root.Length + 1).Replace('\', '/')
            sha256 = (Get-FileHash -Algorithm SHA256 -LiteralPath $file.FullName).Hash.ToLowerInvariant()
        }
    }
}

if ($CMake -eq '') {
    $CMake = Join-Path $CompilerRoot 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
    if (-not (Test-Path -LiteralPath $CMake)) {
        $CMake = (Get-Command cmake.exe -ErrorAction Stop).Source
    }
}
$CMake = (Resolve-Path -LiteralPath $CMake).Path
$ctest = Join-Path (Split-Path -Parent $CMake) 'ctest.exe'
$build = Join-Path $root 'artifacts\native\msvc2022'
if ($Coverage) {
    if ($Sanitize) { throw 'Use separate runs for Coverage and Sanitize.' }
    $build = Join-Path $root 'artifacts\native\coverage'
    $collector = Join-Path $CompilerRoot 'Common7\IDE\Extensions\Microsoft\CodeCoverage.Console\Microsoft.CodeCoverage.Console.exe'
    $runtime = Join-Path $CompilerRoot 'Team Tools\Dynamic Code Coverage Tools\amd64'
    if (-not (Test-Path -LiteralPath $collector)) {
        throw 'Install the Visual Studio Code Coverage Tools component.'
    }
    $sources = @(Get-NfxCoverageSources)
    $env:Path = "$runtime;$env:Path"
}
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
    "-DNFX_COVERAGE=$($Coverage.IsPresent)" `
    "-DOPENJPEG_INCLUDE_DIR:PATH=$openjpeg\openjpeg-2.5.4\src\lib\openjp2" `
    "-DOPENJPEG_CONFIG_DIR:PATH=$static\src\lib\openjp2" `
    "-DOPENJPEG_LIBRARY:FILEPATH=$static\bin\Release\openjp2.lib" `
    "-DTURBOJPEG_INCLUDE_DIR:PATH=$src\src" "-DTURBOJPEG_LIBRARY:FILEPATH=$turboLib"
if ($LASTEXITCODE -ne 0) { throw 'CMake configuration failed.' }
& $CMake --build $build --config Release --parallel 2
if ($LASTEXITCODE -ne 0) { throw 'Native reader build failed.' }
if ($Coverage) {
    $output = Join-Path $root 'coverage\native'
    New-Item -ItemType Directory -Force -Path $output | Out-Null
    $junit = Join-Path $output 'ctest.xml'
    & $ctest --test-dir $build -C Release --output-on-failure --no-tests=error --output-junit $junit
} else {
    & $ctest --test-dir $build -C Release --output-on-failure --no-tests=error
}
if ($LASTEXITCODE -ne 0) { throw 'Native reader tests failed.' }
if ($Coverage) {
    $data = @()
    foreach ($name in @('reader_tests', 'jpeg_tests', 'wavelet_tests')) {
        $exe = Join-Path $build "Release\$name.exe"
        $file = Join-Path $output "$name.coverage"
        & $collector collect -o $file -if $exe $exe
        if ($LASTEXITCODE -ne 0) { throw "Coverage collection failed for $name." }
        $data += $file
    }
    $report = Join-Path $output 'cobertura.xml'
    & $collector merge -f cobertura -o $report $data
    if ($LASTEXITCODE -ne 0) { throw 'Cannot merge native coverage.' }
    # Bind the local test outcomes to the same coverage build. The
    # document builder verifies both digests before printing test counts.
    if ((ConvertTo-Json $sources -Compress) -cne (ConvertTo-Json @(Get-NfxCoverageSources) -Compress)) {
        throw 'Native sources changed during coverage.'
    }
    $execution = [ordered]@{
        report = (Get-FileHash -Algorithm SHA256 -LiteralPath $report).Hash.ToLowerInvariant()
        ctest = (Get-FileHash -Algorithm SHA256 -LiteralPath $junit).Hash.ToLowerInvariant()
        generator = 'Visual Studio 17 2022'
        architecture = 'x64'
        configuration = 'Release'
        cmake = (& $CMake --version | Select-Object -First 1)
        sources = $sources
    }
    $execution | ConvertTo-Json -Depth 4 |
        Set-Content -LiteralPath (Join-Path $output 'execution.json') -Encoding UTF8
    Write-Output "Standalone native coverage written to $report"
}
