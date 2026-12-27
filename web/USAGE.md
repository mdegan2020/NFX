# NFX Web · Offline metadata reader

Open **inspect.html** directly to try the reader. Choose a NITF 2.1 file,
then select a logical sensor within an image. The inspector reports bytes
read for each operation. It never requests image data. It displays unknown
numbers as the word “unknown” for readability.

## Use the module in a worker

Use the complete matching package directory. Its ES entry point is
`index.js`, with [TypeScript declarations](index.d.ts) and `nfx.wasm`.
There are no runtime dependencies. Bundle the module and embed the WASM
as bytes using your build system. Alternatively, send a Uint8Array or
ArrayBuffer to a module worker at initialization. No URL is required.

```js
import { createNfxMetadata, NfxError } from "nfx-web";

export async function load(wasmBytes, file, segment, attachment) {
    const reader = await createNfxMetadata({ wasmBytes });
    const info = await reader.inspectNitf(file);
    const result = await reader.readSensrb(file, { segment, attachment });
    return { info, result };
}
```

With a local copy, change the import to `"./index.js"`. To bundle the
[worker example](examples/worker.js), resolve `nfx-web` to this package
and send `{ id, wasmBytes }` first. Use the same reader and native File
object for inspection and selection to reuse the index. A new worker
message with a file creates a new object. Applications making repeated
selections can keep the file inside their worker.

- Choose `segment` from `info.images[i].index` and `attachment` from
  `info.images[i].sensrb[j].attachment`. Both start at 1. There is no
  automatic choice, even if only one attachment exists.
- Detached decoding is synchronous. Call `reader.decodeSensrb(records)`
  with an array of ordered Uint8Array **payloads** for a single attachment.
  Exclude all eleven tag and length bytes from each record.
- The optional second argument of inspection and detached decoding is
  `{ maxBytes }`. For file selection, include `maxBytes` alongside the
  selectors. Each operation charges only its own reads. Budget for
  indexing on a cold read. There is no default file-size ceiling.
- Catch `NfxError` and branch on `error.code`. An offset can be zero.
  See the [contract](CONTRACT.md) for fields, errors and byte locations.

## Use a self-contained script

The classic script `nfx.js` exposes `await createNfxMetadata()` on the
global object and already contains the module bytes. The classic worker
`nfx.worker.js` is also a complete script. Bundle it as text to launch
without a server, subject to your application's worker and WASM policy.
For a page opened via `file:`, use this classic worker or the standalone
inspector. Some browsers reject ES module workers for a local file
origin. The ES worker is intended for bundling in an application.

```js
const url = URL.createObjectURL(new Blob([workerSource], { type: "text/javascript" }));
const worker = new Worker(url);
worker.onmessage = ({ data }) => {
    if (data.error) console.error(data.id, data.error.code, data.error.offset);
    else console.log(data.id, data.value);
};
worker.postMessage({ id: 1, file });
worker.postMessage({ id: 2, file, selection: { segment: 1, attachment: 1 } });
// Once finished, call worker.terminate() and URL.revokeObjectURL(url).
```

Send `{ id }` to get version information or `{ id, records }` for detached
decoding. Set `maxBytes` at the message root for inspection or detached
payloads and inside `selection` for file reads. Match responses by `id`.
Responses use structured cloning, so they preserve NaN. The ES worker
accepts one successful initialization. A failed first attempt can be
retried. The embedded worker always uses its built-in binary and rejects
attempts to supply another module.

## Interpret the result

`result.sensor` follows the public MATLAB property names. Arrays retain
empty and singleton shapes. Unknown numeric values are NaN and absent
scalars are null. JSON turns both into null, so retain `result.audit`
alongside the sensor. Its unknown entries include paths and indices.
Text rows keep their padding. Time groups merge by first-seen type with
all samples in source order. The audit preserves each physical run,
duplicate timestamps and uncertainty references before and after merging.

Schema 1 is read-only. It covers direct image SENSRB records including
TRE overflow and continuations. It does not decode image pixels, certify
geometry, filter samples, build a camera or validate a complete file.

Keep [LICENSE](../LICENSE) and [runtime notices](NOTICES.txt) with every
redistribution, including the self-contained scripts and HTML.
