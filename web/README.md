# NFX Web

Offline, read-only NITF 2.1 metadata for browsers and workers. The package
has an independent version and uses schema 1. See the [contract](CONTRACT.md)
and [worker-safe declarations](index.d.ts). The reader indexes NITF 2.1
segments, image metadata, TREs and overflow. It decodes all fifteen
SENSRB modules, including split time series, numeric and text samples,
and both original and resolved uncertainty targets. See
[values and provenance](CONTRACT.md#values-and-provenance) for audit
offsets, unknown fills and logical group numbering. Structural checks
leave camera geometry and timeline admission to the caller.

## Offline integration kit

See the [consumer guide](USAGE.md) for selectors, read budgets, workers
and the ES factory. To create the self-contained handoff, configure
the SDK as below and run `python -B web/package_reader.py` with Python
3.10+ and Node 22+. Set `TSC_JS` to the full path of TypeScript's
`bin/tsc` to check a standalone consumer as well. The script builds and
tests a local package and writes a versioned .zip and .tgz under
`output/nfx-web/`. It contacts no registry. The archive's
[handoff guide](HANDOFF.md) describes its layout. Extract it and run
`node verify.mjs` to test the copy, including the synthetic fixtures.

## Build and run offline

Install [WASI SDK 25.0](https://github.com/WebAssembly/wasi-sdk/releases/tag/wasi-sdk-25)
and set `WASI_SDK_PATH` to its root. With Node 22 or newer, run
`node web/build.js` from the project root. No package installation is
needed for that build. The output under `web/dist/` is local and ignored.

- Open `inspect.html` directly for the standalone demonstration.
- Import `createNfxMetadata` from `index.js` and pass `{ wasmBytes }` from
  the adjacent `nfx.wasm`. The declarations are in `index.d.ts`.
- Use `nfx.worker.js` as the complete worker script. It contains the WASM.
  Post `{ id, file }` to inspect or `{ id, file, selection: { segment: 1,
  attachment: 1 } }` to read one sensor. Post `{ id, records }` for detached
  decoding. Receive `{ id, value }` or `{ id, error }`. The separate
  [worker source](examples/worker.js) accepts bytes at initialization
  for bundlers that supply them explicitly.
- Load the classic `nfx.js` bundle to call the global
  `await createNfxMetadata()` without arguments.
- Distribute the accompanying LICENSE and [runtime notices](NOTICES.txt).

Use only the matching, trusted package binary. No filesystem, network or
WASI imports are available to it. Content security policies must permit
WebAssembly compilation and the chosen worker source.

Run `node --test web/tests/*.test.js` after the build. For headless
verification, install the development dependencies from `web/package.json`
and Playwright's matched Firefox build. With Chrome and Edge installed,
run `node web/tests/browsers.js` or name specific browsers on the command
line (`chrome`, `edge`, `firefox`). The harness opens the local HTML with
networking disabled and runs the embedded worker in each browser.
It also tests a bundled ES module worker on an in-memory page origin,
with the worker offline and all external requests blocked.

Build the independent C++17 library and tests with CMake 3.20+.

```sh
cmake -S native/metadata -B artifacts/metadata -DCMAKE_BUILD_TYPE=Release
cmake --build artifacts/metadata --config Release
ctest --test-dir artifacts/metadata -C Release --output-on-failure
```

## Contract checks

Run from the repository root with Node 22 or later. The tests use built-in
Node modules. For declaration checks use TypeScript 5.9.3.

```sh
node --test web/tests/contract.test.js
tsc -p web/tests/tsconfig.json
node web/tests/export.js
```

The last command exports the small contract kit into ignored
`web/tests/data/`. Each JSON document names its ordered binary payload
files and gives either a decoded result with audit information or the
expected error fields. The two-image file has three logical attachments.
Its first image has a single record followed by a split attachment.
The second image uses all fifteen modules. A second file exercises the
same split across an inline area and a TRE overflow DES, with a second
attachment in the other image. A third file puts 30,000 posts across
twelve physical records, with a second independent attachment. These
test files are synthetic, built from [fixture source](tests/fixtures.js)
and the [scanner generator](tests/scale.js).

## MATLAB reference checks

Build the package first. In a fresh MATLAB session with `web/tests` on
the path, run the current comparison from the checkout root.

```matlab
runMetadataParity()
% Include nine additional selections from the local tests/data/m11/suite directory.
runMetadataParity(M11=true)
```

Node must be on PATH. The runner exports the common cases and the extra
[parity probes](tests/parity.js) to ignored storage. It compares the
current readers on all public fields, numeric fill locations and
rejections. Accepted detached records must replay byte for byte in MATLAB.
The extra cases exercise malformed counters and dates, the level-8
scanner exception, cross-record references and independent fills.

### Compare the two MATLAB baselines

Run the export above first. Use a clean MATLAB session per revision with
only that checkout's `src` and the current `web/tests` on the path. With
the current repository as the working directory, capture one result per
revision under the ignored test directory. Check `which nfx.SENSRB` first.

```matlab
folder = fullfile(pwd, 'web', 'tests', 'data');
exportMatlabReference(folder, fullfile(folder, 'm11.json'))
```

Use `m10.json` for the original baseline (`20be5fad`) and `m11.json` for
the interoperability baseline (`c1ce962`). Compare from the project root.

```sh
node web/tests/compare.js 20be5fad web/tests/data/m10.json
node web/tests/compare.js c1ce962 web/tests/data/m11.json
```

The original reader at `20be5fad` rejects an early split, the three files
containing early breaks and the alternate latitude spelling. The reader at
`c1ce962` accepts them and reads all nine logical attachments across the
three synthetic files. Both reject an orphan and a mismatched continuation.
Their internal diagnostic labels can differ. The comparison preserves these
differences and checks all 90 public properties, singleton arrays and numeric
fill paths for every successful detached case and file selection.

The MATLAB byte replay check at `c1ce962` rejected two permitted encodings.
Both current readers accept them. Appendix Z, section Z.4.8.2 allows
zero-padded loop indices. The web reader preserves `11c01.1` in the audit.
Both readers resolve it to `11c1.1`. Section Z.5.1.5 permits populated generation
fields at generation zero. Both readers retain each value or fill.
Ignore these fields when interpreting an unadjusted sensor.

## External inventory checks

Run `node web/tests/corpus.js path/to/manifest.json` for positive cases
from a local NFX [interoperability corpus](../tests/interop/README.md).
The test uses bounded file reads, checks image and segment dimensions
against the manifest, and verifies that no requested range overlaps
pixel data. Pixel- and full-file validation negatives have different
scope and are excluded. Malformed metadata controls run in the ordinary
test suite. All source products, extracted bytes and reports stay local.

Add `--decode` to process every inventoried SENSRB. This independently
slices the listed payloads, checks the physical-to-logical mapping and
reports the total number of attachments, records and time samples.

For the optional qualification corpus, use its `suite` directory. Run
the following command from the repository root.

```sh
node web/tests/corpus.js tests/data/m11/suite/manifest.json --decode --m11
```

Use `--m11` only for that fixture set. Omit it when exploring a different
corpus, including the smaller `tests/data/m11/qualification` directory.

The `--m11` check verifies 27 readable products, 55 images and 160,000
time/value pairs against the physical bytes. If the manifest includes
the 14 full-reader negative controls, the metadata test checks them
separately. Five legacy/NSIF headers are unsupported, one image extension
has a malformed length, one SENSRB has a blank required field and the
remaining seven permit inventory without interpreting the rest of the
file. Successful inspection alone is insufficient to validate a product.

To test a trusted extracted kit in all three browsers, build the matching
checkout, install the browser test dependencies above and run

```sh
node web/tests/browsers.js --m11 path/to/extracted-kit
```

This uses the qualification suite and the three kit fixtures as disk-backed
files. It compares cold worker replies to the ES build, checks the
budget for each selection and issues nine concurrent detached requests.
All products remain local.

For a MATLAB comparison of the same nine SENSRB-bearing products, pass
the containing suite directory as the third argument of
`exportMatlabReference`. Append that directory to each `compare.js`
command. The original baseline agrees on four selections (65,000 posts)
and rejects five with alternate padding or early splits. The interoperability
baseline agrees on all nine. No corpus or reference output is distributed
with the reader.

## Qualification

The [web manual](../manuals/NFX-Web.tex) includes requirements, integration
examples, the build and the test plan. Use
`python manuals/build.py --web-only` to build a local PDF.

After compiling the native metadata tests and web package, run the
following from the checkout root. Adjust the executable path for other
generators and platforms.

```sh
node web/tests/differential.js artifacts/metadata/Release/metadata_replay.exe
node web/tests/endurance.js 500
```

The first command cross-checks native and WASM outcomes and locations
for deterministic vectors including truncations, bad counts, signed
coordinates, optional modules and overflow. Repeat with a separate
`-DNFX_METADATA_SANITIZE=ON` build for AddressSanitizer checks. Both
targets share a parser. Contract fixtures and the frozen MATLAB readers
supply independent expected values.

The endurance harness repeats inspection, warm file selection, detached
decoding, late corruption and recovery. It checks every post every cycle
and reports local timings and WASM linear memory before and after the
measured interval. JavaScript heap and total process memory are separate.

With CMake on PATH and Visual Studio 2022 Code Coverage installed, run
`./web/tests/coverage.ps1` in PowerShell. To choose a specific installation,
pass `-CompilerRoot` with its Visual Studio 2022 installation path.
The script reports the union of native production lines across the
standalone tests and replay driver, and Node coverage of the generated
ES entry point. It excludes test drivers,
the SDK, WASM-only glue and example wrappers. Outputs remain under
ignored `web/coverage/` and `web/tests/output/`. A covered line does
not establish that all branches or semantic cases were exercised.
