# NFX Web integration kit

Open `package/inspect.html` and choose `fixtures/overflow.ntf`. Image 1, attachment 2 spans an
inline record and an overflow DES. Its first time series has four posts
at times 1, 2, 2 and 1. Image 2, attachment 1 exercises all fifteen
modules. Each image in these examples has just one pixel.

Open `fixtures/scanner.ntf` for a larger continuation example. Image 1,
attachment 1 spans twelve records and contains six types (06a, 06b,
06c, 07b, 07c and 07d) with 5,000 posts each. An independent second
leader follows the continuations. This structural stress case repeats
times intentionally. It does not represent a usable camera trajectory.

## Integrate

Read the usage guide in `package/README.md` and the contract in `package/CONTRACT.md`.
Use the matching files under `package/` as a unit. The included .tgz
contains the same package, suitable for a local offline npm install.
Keep the license and notices with copies. NFX Web has a version
independent of the MATLAB and native imagery APIs. Read
`package/package.json` for the package version and `reader.schemaVersion`
for the result schema.

- The supported ES entry point is `package/index.js`, with declarations
  in `package/index.d.ts`. Supply the bytes in `package/nfx.wasm`.
- For a standalone worker, use `package/nfx.worker.js` as the worker
  source. It already contains the binary. The ES worker example under
  `package/examples/` accepts caller-supplied bytes for a custom bundle.
- Transport both the sensor and audit. Unknown fills have explicit JSON
  paths. Original and resolved uncertainties remain separately visible.
  Use the ordered posts as delivered and apply your own admission rules.

## Verify locally

With Node 22 or later, run `node verify.mjs` in the extracted directory.
No install, network, MATLAB or pixel codec is needed. The check exercises
nine detached cases, seven small file selections and every time and
value in the larger example.
`SHA256SUMS` lists the contents for checking a copy.

Each detached JSON file lists its ordered .bin payloads, excluding the
TRE envelopes. Positive cases include the expected sensor and audit.
Negative cases list the required diagnostic fields. Each file-level JSON
document maps logical selections to the same expectations. All fixture
bytes are synthetic. The original MATLAB baseline at `20be5fad` and
the interoperability baseline at `c1ce962` differ on early continuation
breaks and alternate numeric spellings. The browser reader follows the
latter for these cases. The fixtures retain the original wire bytes.
