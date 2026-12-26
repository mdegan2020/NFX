# Optional native image reader

Add only `src` to the MATLAB path. MATLAB decoding is always available with
`Backend="matlab"`. See [reader options](../READING.md#decoder-selection).
The standalone C++17 library reads unsigned 8- and 16-bit NC blocks and
predictive lossless JPEG (C5 and M5). It returns column-major image data. The gateway
owns MATLAB arrays. Header and TRE interpretation, validation and creation
of NFX objects stay in MATLAB.

For C5 and M5, MATLAB validates the block directory and any mask table.
Native workers decode separate blocks into disjoint output rectangles.
The caller participates in the thread budget. The gateway starts no more
workers than the block count, hardware concurrency or requested `Threads`.
Workers use private codec state and make no MATLAB API calls. Failures
discard the whole output and report the earliest failed block in file order.

## Windows MEX

Use 64-bit MATLAB, Visual C++ 2022 with the x64 tools, the Windows SDK and
CMake 3.21 or newer. From the repository root in MATLAB, run the following.

```matlab
mex -setup C++
binary = buildNativeReader();
results = runTests(NativeReader=true);
```

The first build downloads [libjpeg-turbo 3.2.2](https://github.com/libjpeg-turbo/libjpeg-turbo/releases/tag/3.2.2)
and verifies the pinned SHA-256 digest. For an offline build, place the
release asset at `artifacts/libjpeg-turbo/libjpeg-turbo-3.2.2.tar.gz`.
Windows tar extracts it under `artifacts/libjpeg-turbo`. The static build
needs no JPEG DLL or separate assembler. Include the
[third-party notices](../THIRD_PARTY_NOTICES.md) with any binary distribution.

The build runs CTest before linking the MEX. It uses Visual Studio's
CMake or a `cmake.exe` on PATH. Use `buildNativeReader(CMake=path)` for
a specific executable. Build output stays under `artifacts/native` and
the ignored binary is `src/+nfx/+internal/readerMex.mexw64`. Close any
other MATLAB sessions using that binary before rebuilding. To return to
source-only use, select `Backend="matlab"` or unload and remove the binary.
The [OpenJPEG MEX](../prototypes/openjpeg/README.md#in-memory-mex-backend)
has a separate build.

## Standalone tests

The core and tests do not require MATLAB. Use a fresh build folder when
switching compilers. For MSVC on Windows, this script locates the
AddressSanitizer runtime supplied by the optional Visual Studio component.

```powershell
$vs = 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools'
.\tools\buildNativeReader.ps1 -CompilerRoot $vs
.\tools\buildNativeReader.ps1 -CompilerRoot $vs -Sanitize
```

Other C++17 toolchains can use CMake directly with libjpeg-turbo 3.2.2
development files installed. To supply explicit paths, set
`TURBOJPEG_INCLUDE_DIR` and `TURBOJPEG_LIBRARY` during configuration.

```sh
cmake -S native -B artifacts/native/check -DNFX_SANITIZE=ON
cmake --build artifacts/native/check --config Release
ctest --test-dir artifacts/native/check -C Release --output-on-failure
```

The library borrows nonoverlapping input and output storage for a synchronous
call. Check the plan before allocation and discard the entire result on
failure. The public MATLAB methods return the usual `ok` and `status`
outputs. No MEX or host I/O is required by the portable Coder probes.
