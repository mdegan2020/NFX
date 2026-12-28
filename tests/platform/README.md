# NFX MATLAB platform qualification

Use the same source ZIP for each MATLAB release. The kit targets MATLAB
R2023b and newer. Run the suite on a normal MATLAB installation with the
JVM, Image Processing Toolbox and a writable local folder. Git, Node, MEX
gateways, the OpenJPEG executable, Codex and outside files are unnecessary.
The tests create synthetic data locally and delete temporary files.
The default large-data checks include sparse-file offsets. Use a local
filesystem with space for the tests and results.

## Run on the target machine

Extract the ZIP to a **new** directory and make it MATLAB's current folder.
Start a fresh session with any other NFX installations off the path.
Keep the subdirectories off the saved path. The runner sets up its own
temporary search path and restores it on return.

```matlab
report = runPlatformTests;
disp(report.archive)
assert(report.allRequestedPassed)
```

Use `runPlatformTests(LargeData=false)` for a shorter diagnostic run.
Only the full selection counts as a complete platform test. Progress is
captured in the test log. The runner checks the file inventory and SHA-256
digests, records the actual MATLAB release, compares the product version
to the manifest and checks that both NFX gateways are absent. It runs
`runTests(OpenJPEG='', LargeData=true)` by default, which excludes
optional codec, gateway and local corpus cases. A passing result applies
only to the release and selections recorded.

## Optional Coder checks

On a machine with MATLAB Coder, a license and a selected C compiler, use
`report = runPlatformTests(Coder=true)` to include the reference and
generated MEX probes. The result ZIP will include `coder.zip`. Missing
prerequisites or skipped compilation leave `allRequestedPassed` false.
If only a licensed Coder installation is available, run
`report = runCoderTests` separately and return that archive instead.
The bundled `CODER_TESTS.md` describes reference-only
and additional source generation modes.

## Return and compare results

Keep the ZIP identified by `report.archive` for each run, including runs
that fail. It contains `results.json` and, when available, `tests.log`,
`platform.json`, `api.txt` and the Coder archive. Review diagnostics
and paths before sharing results. The Coder archive may include generated
sources, build logs and host or compiler details. Use separate folders
when extracting result ZIPs.

```matlab
before = readlines(fullfile('before', 'api.txt'));
after = readlines(fullfile('after', 'api.txt'));
removed = setdiff(before, after)
added = setdiff(after, before)
```

Run this comparison on the same MATLAB release when evaluating a change
to NFX. Inspect additions and removals, including changes to method kind
or arity. Reflection can flatten arguments blocks to `varargin`. Unit
tests cover option names, defaults and call behavior separately.

## MAT checkpoints between two installations

Only load checkpoints you produced and trust. Keep both the source folder
and original test files at the **same absolute paths**. In the older
MATLAB session, run the following after a successful platform test.

```matlab
folder = platformCheckpoints("save")
```

In a fresh session of the newer MATLAB release, open the same kit and
supply the printed path. Retain the console output with the test results.

```matlab
platformCheckpoints("check", "C:\path\printed\by\the\producer")
```

This verifies v7 and v7.3 checkpoints, physical SENSRB records,
deferred and loaded images, masks, collections and byte-for-byte NITF
rewrites. A check within one MATLAB release exercises the machinery
only. MAT files are local checkpoints. Retain the original NITF sources
for long-term storage. The result ZIP excludes these checkpoint files.

## Build the ZIP in the NFX repository

Developers can run `python -B tests/platform/export.py` with Git and
Python 3.10 or later from the repository root. The exporter selects the
committed source at HEAD, checks the MATLAB and C++ version strings and
writes a source ZIP under `output/qualification`. Compare its printed
SHA-256 digest before unpacking. Use only a trusted copy of the kit.
The internal manifest detects accidental changes after extraction.
