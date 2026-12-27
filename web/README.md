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
attachment in the other image. The kit is synthetic and is
rebuilt from [test source](tests/fixtures.js).

## MATLAB reference checks

Run the export above first. Use a clean MATLAB session per revision with
only that checkout's `src` and the current `web/tests` on the path. With
the current repository as the working directory, capture one result per
revision under the ignored test directory. Check `which nfx.SENSRB` first.

```matlab
folder = fullfile(pwd, 'web', 'tests', 'data');
exportMatlabReference(folder, fullfile(folder, 'm11.json'))
```

Use `m10.json` for the earlier revision. Compare from the project root.

```sh
node web/tests/compare.js 20be5fad web/tests/data/m10.json
node web/tests/compare.js c1ce962 web/tests/data/m11.json
```

The original reader at `20be5fad` rejects an early split, its enclosing
file and the alternate latitude spelling. M11 at `c1ce962` accepts them.
Both reject an orphan and a mismatched continuation. Their internal
diagnostic labels can differ. The comparison preserves these differences
and checks all 90 public properties, singleton arrays and numeric fill
paths on each successful result.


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
