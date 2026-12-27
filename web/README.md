# NFX Web

Offline, read-only NITF 2.1 metadata for browsers and workers. The package
has an independent version and uses schema 1. See the [contract](CONTRACT.md)
and [worker-safe declarations](index.d.ts). NFXW0 defines the interface
and reference cases. Runtime support lands in the following milestones.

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
The second image uses all fifteen modules. The kit is synthetic and is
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
