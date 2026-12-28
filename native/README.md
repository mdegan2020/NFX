# Optional native image reader

Add only `src` to the MATLAB path. MATLAB decoding is always available with
`Backend="matlab"`. See [reader options](../READING.md#decoder-selection).
The standalone C++17 library reads unsigned 8- and 16-bit NC blocks,
predictive lossless JPEG (C5 and M5) and lossless NPJE/EPJE (C8).
C8 components share one precision from 8 through 16 bits. The output uses
one byte for 8 bits and two bytes for 9–16 bits. Rebuild older gateways to
enable the intermediate precisions. MATLAB checks for this capability
before selecting a compiled decoder and retains the source-only path.
It returns column-major image data. The gateway
owns MATLAB arrays. Header and TRE interpretation, validation and creation
of NFX objects stay in MATLAB.

Include `<nfx/reader.hpp>` and call `nfx::version()` to identify the linked
reader. It returns a borrowed, null-terminated string valid for the
lifetime of the library. The [1.x policy](../manuals/NFX-Requirements.tex)
covers documented C++17 source calls. Rebuild and relink when upgrading.
In MATLAB, `[v, builds] = nfx.version()` reports the package identity
and the versions of available gateways. The reader ABI and the codec
release remain separate from this product version.

With Visual Studio Code Coverage Tools installed, add `-Coverage` to the
standalone PowerShell build for a separate instrumented configuration.
The merged report is `coverage/native/cobertura.xml`. Count unique lines
under both `native/src` and `native/include` across executables, as described
in the [coverage manual](../manuals/NFX-Coverage.tex). The XML root also
includes test and library code. Run `-Sanitize` separately.

For C5 and M5, MATLAB validates the block directory and any mask table.
Native workers decode separate blocks into disjoint output rectangles.
The caller participates in the thread budget. The gateway starts no more
workers than the block count, hardware concurrency or requested `Threads`.
Workers use private codec state and make no MATLAB API calls. Failures
discard the whole output and report the earliest failed block in file order.

For C8, MATLAB validates the codestream profile, subheader and J2KLRA
before invoking the gateway. The gateway preflights all SIZ markers and
the aggregate sample count before allocating outputs. Independent OpenJPEG
decoders use the tile-part index and decode one tile at a time, transposing
directly into the final arrays. A batch shares one codec thread budget,
bounded by reported hardware concurrency. For long runs of single-band
tiles, each worker takes the next available tile and reuses its decoder
within a segment. For short runs, large tile directories and multiband
images, the library splits the thread budget among active segment decoders.
For a multithreaded OpenJPEG pool, each segment has a coordinating thread
in addition to its share of the workers. The Windows static builds disable
the codec's initial `OPJ_NUM_THREADS` lookup. When using an external build,
leave that variable unset to avoid creating an extra pool at startup.
The gateway waits for all workers and discards every result on failure.
No Parallel Computing Toolbox is required.

## Region reads

Use [`ImageSegment.readRegion`](../READING.md#read-a-region-or-overview)
from MATLAB. The NITF layer selects NC blocks, gathers intersecting JPEG
frames or reads selected JPEG2000 tile-parts. It remaps compact directories
to the requested rectangle without changing the original segment. A C5
scan can still need most of the encoded bytes to locate a late block.

The C++ `Region` stores a zero-based origin and extent in the requested
resolution grid. A default-initialized region selects the entire source.
`plan_jpeg` returns the cropped output shape. `plan_wavelet` returns the
source shape for a `WaveletJob`. Use `region.resolve(source, true).shape(source)`
for its output. Both plans apply the sample budget to the output.
OpenJPEG uses the requested reduction level and the reader copies only
the intersecting part of each decoded tile. The NC path uses the
single-block decoder. If your gateway lacks region support, install a
matching build or rebuild with `buildNativeReader()`.

## Windows MEX

Use 64-bit MATLAB, Visual C++ 2022 with the x64 tools, the Windows SDK and
CMake 3.21 or newer. Run the build from the root of the source ZIP or
repository. The `runTests` calls on this page require the full repository.

```matlab
mex -setup C++
binary = buildNativeReader();
% In the full checkout, also run the MATLAB integration tests.
% results = runTests(NativeReader=true);
```

The first build downloads two source archives and verifies their pinned
SHA-256 digests. Offline builds use the same cache paths.

- [libjpeg-turbo 3.2.2](https://github.com/libjpeg-turbo/libjpeg-turbo/releases/tag/3.2.2)
  goes in `artifacts/libjpeg-turbo/libjpeg-turbo-3.2.2.tar.gz`.
- [OpenJPEG 2.5.4](https://codeload.github.com/uclouvain/openjpeg/zip/refs/tags/v2.5.4)
  goes in `artifacts/openjpeg/openjpeg-2.5.4-source.zip`.

The static build needs no codec DLL or separate assembler. Include the
[third-party notices](../THIRD_PARTY_NOTICES.md) with any binary distribution.

The build runs CTest before linking the MEX. It uses Visual Studio's
CMake or a `cmake.exe` on PATH. Use `buildNativeReader(CMake=path)` for
a specific executable. Build output stays under `artifacts/native` and
the ignored binary is `src/+nfx/+internal/readerMex.mexw64`. Close any
other MATLAB sessions using that binary before rebuilding. To return to
source-only use, select `Backend="matlab"` or unload and remove the binary.
The [OpenJPEG MEX](../prototypes/openjpeg/README.md#in-memory-mex-backend)
has a separate build and remains the in-memory encoder. Run
`runTests(NativeReader=true, OpenJPEG=encoder)` with the OpenJPEG CLI
executable to include mixed multi-segment JPEG2000 tests.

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
and OpenJPEG 2.5.4 development files installed. To supply explicit paths,
set `TURBOJPEG_INCLUDE_DIR`, `TURBOJPEG_LIBRARY`, `OPENJPEG_INCLUDE_DIR`
and `OPENJPEG_LIBRARY` during configuration. Set `OPENJPEG_CONFIG_DIR`
if the generated OpenJPEG header is in a different directory.

```sh
cmake -S native -B artifacts/native/check -DNFX_SANITIZE=ON
cmake --build artifacts/native/check --config Release
ctest --test-dir artifacts/native/check -C Release --output-on-failure
```

The library borrows nonoverlapping input and output storage for a synchronous
call. Check the plan before allocation and discard the entire result on
failure. The public MATLAB methods return the usual `ok` and `status`
outputs. No MEX or host I/O is required by the portable Coder probes.
