# Build an NFX release

Use the repository checkout for release engineering. For installation,
read the [library instructions](INSTALL.md),
[Windows accelerator instructions](ACCELERATORS.md) and
[release notes](../RELEASE_NOTES.md). The packaged READMEs link
directly to the included files. NFX Web has its own
[build and version](../web/README.md).

## Host and identity

The tested packaging host uses Windows x64, MATLAB R2026a Update 4,
Image Processing Toolbox for regression tests, Visual Studio 2022 with
C++ and Code Coverage Tools, CMake, Git, Python 3.10+ and pdfLaTeX.
Use Python and pdfLaTeX on PATH. For the pinned codec and toolchain
setup see the [build manual](../manuals/NFX-Build.tex). The ordinary
MATLAB installation has fewer dependencies.

Set the same product version in [version.m](../src/+nfx/version.m)
and [version.hpp](../native/include/nfx/version.hpp). Update the
[changelog](../CHANGELOG.md), [release notes](../RELEASE_NOTES.md)
and version examples. Keep the toolbox GUID
`00b1cf88-0066-4bab-b132-56d98767c7a6` across updates.
The [R2026a toolbox format](https://www.mathworks.com/help/releases/R2026a/matlab/ref/matlab.addons.toolbox.toolboxoptions.html)
uses numeric versions. NFX maps `1.0.0-rc.N` to `0.99.0.N` in
Add-On Manager. A stable version such as `1.0.0` maps to itself.

## Check the MATLAB TRE catalog

When adding or changing a TRE, update [TRE_SUPPORT.md](../TRE_SUPPORT.md#catalog)
in the same revision. Keep [CURRENT_TRES.md](../CURRENT_TRES.md) as a
navigation page. The Markdown table is maintained by hand.

1. Run `python manuals/build.py` and compare the MATLAB guide's **Concrete
   tagged record extensions** table with the Markdown catalog. Check each
   class and its lookup columns, including the three metadata wrappers.
   [The manual builder](../manuals/build.py) reads the class declarations
   and typed methods on File, ImageSegment and TextSegment.
2. Check wire tags against [recognition](../src/+nfx/private/knownTRE.m)
   and [display dispatch](../src/+nfx/private/displayTRERecords.m).
   Compare lookup availability with [attachment](../src/+nfx/+internal/TREStore.m)
   and [wrapper placement](../src/+nfx/private/wrapperLegal.m) before describing
   where a record can be added.
3. Check the [validation limits](../TRE_SUPPORT.md#validation-boundaries)
   and [opaque tags](../TRE_SUPPORT.md#remaining-definitions). Update links
   in the reader and test guides when a section moves. Keep measured test
   results with the coverage manual for the corresponding release.

## Prepare the test inputs

Use two clean copies of the same revision, with identical line endings.
Keep the second one free of MEX binaries. Use the same absolute path to
a local, independently checked corpus manifest for both runs. The
[interoperability instructions](../tests/interop/README.md) describe
the format and options for building a reference set. The public files,
derived cases and local measurement inputs are separate from Git.
Record which cases ran and review the coverage manual before distributing.

From the primary checkout in PowerShell, select Visual C++ 2022 in MATLAB
first with `mex -setup C++`. Close other sessions holding the two gateways.

```powershell
$vs = 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools'
.\tools\setupOpenJPEG.ps1
.\tools\buildNativeReader.ps1 -CompilerRoot $vs -Sanitize
.\tools\buildNativeReader.ps1 -CompilerRoot $vs -Coverage
matlab -wait -batch "buildtool gateways"
```

The gateway task runs the Release CTest programs, compiles both gateways
and records their hashes and native build inputs in
`artifacts/release/gateways.json`. A new compilation changes that evidence.
Use the MATLAB and native test plans for the full verification matrix.
Keep all test logs local and check the exit status at every step.

In the primary checkout, set `manifest` to the local manifest path and
`encoder` to the OpenJPEG 2.5.4 executable. Include the checkout's
`manuals` folder in the session path for the coverage helper.

```matlab
result = runManualCoverage(OpenJPEG=encoder, OpenJPEGMex=true, ...
    NativeReader=true, LargeData=true, Corpus=manifest);
assertSuccess(result)
```

In a fresh MATLAB session at the second checkout, select its `src` and
`manuals` folders for that session. Remove other NFX paths from that
session, including the accelerator directory. Use the same `manifest`.

```matlab
result = runManualCoverage(SourceOnly=true, OpenJPEG='', ...
    LargeData=true, Corpus=manifest);
assertSuccess(result)
```

Copy the second checkout's `coverage/nfx/cobertura.xml` and
`coverage/nfx/execution.json` to `coverage/source` in the primary checkout.
The accelerated pair stays in `coverage/nfx`. Retain the matching
`coverage/native` XML and JSON files from the native coverage build.

## Assemble and check

Use a clean Git checkout with the required measurements and unmodified
binaries. From the primary root, run the following commands separately.

```powershell
python -B -m unittest discover -s manuals
python -B -m unittest discover -s tests/platform
python -B -m unittest discover -s tests/release
matlab -wait -batch "buildtool package"
matlab -wait -batch "buildtool verify"
```

The default `buildtool` checks MATLAB sources and validates
[completion metadata](../src/resources/functionSignatures.json).
`buildtool test` runs the default MATLAB regression selection.
`package` and `verify` use the full measured runs above. They rebuild
the manuals and compare each recorded class count with a fresh MATLAB
selection using the same test tags. They check the measured files,
compare the binaries to the build and execution records and select the
distribution files from Git.

The discovery, package, source and installation checks run in separate
MATLAB sessions with a private startup script, temporary preferences
and a session path restricted to the MATLAB installation before each
check. The installer uses a private add-on folder and refuses to replace
an existing NFX installation. It uses the
[MATLAB installer](https://www.mathworks.com/help/releases/R2026a/matlab/ref/matlab.addons.install.html)
in a self-closing `-r` session. The test installs the candidate,
removes it, installs a disposable older-version fixture and replaces
it with the candidate. It checks file bytes and path resolution,
exercises acceleration and MATLAB fallback, then removes the toolbox.
The source ZIP is tested in a separate session. Logs are under
`artifacts/release`. Failures leave a temporary workspace for inspection.
A successful first qualification also saves
`artifacts/release/v1.0.0-qualification.json`. Keep this local record
of all three file hashes and the measurement hashes with the logs.
Both repeat builds and verification require it. The checks inspect the
structure of the toolbox signature. They make no publisher trust claim.

## Review the outputs

The versioned folder `output/release/v1.0.0` contains three artifacts
and `SHA256SUMS`. Each distribution includes a `release.json` inventory
with hashes for the files beside it, the full source revision and the
build host's MATLAB version. The two library distributions contain
manuals 1–7. Find all eight PDFs under `output/pdf`.

For a repeat build, run `buildtool package` again without changing the
source, toolchain, measurements or binaries. The task retains a previously
verified distribution and checks the fresh build against the same inputs.
It installs a private copy of the retained set after checking the local
record again. The two ZIPs must match byte for byte. Compare all installed toolbox files,
the version, GUID, installation paths, guide and release floor. MATLAB
generates per-build package metadata and signs the installer. Keep the
exact installer and its checksum together. NFX preserves MATLAB's package
and MEX bytes. A fresh MEX compile introduces a new embedded identifier.

If inputs change, archive the previous output folder, qualification
record and logs together before assembling another distribution. A published
tag must continue pointing to the original revision. No build task
uploads files or creates tags.
Keep generated artifacts and evidence out of Git.

## Publish a stable release

1. Verify the clean commit, the three package hashes, the eight PDF
   revisions and the upgrade path. Keep the local qualification record.
2. In a separate publishing directory, copy the three qualified files
   and the eight PDFs. Start `SHA256SUMS` with the three original entries
   and append the SHA-256 values and filenames of the PDFs. Leave the
   build output and its three-entry checksum file intact.
3. Create an annotated version tag at the qualified commit. Include the
   checksums in the annotation. Push the branch and tag together.
4. Prepare a draft GitHub release for the existing tag. Use the release
   notes with links pinned to the tag. Upload only the three packages,
   eight PDFs and combined `SHA256SUMS`. Exclude test inputs, platform
   kits, local logs and qualification records.
5. Compare the draft downloads with the staged bytes. Publish the
   verified draft and check the public downloads and tag again.
