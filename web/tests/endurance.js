// Measure locally without exposing WASM internals in the public API.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { performance } from "node:perf_hooks";
import { createNfxMetadata } from "../dist/index.js";
import { ascii, minimal } from "./fixtures.js";
import { scanner, verifyScale } from "./scale.js";

const iterations = Number(process.argv[2] ?? "100");
assert.ok(Number.isSafeInteger(iterations) && iterations >= 1);
const wasmBytes = readFileSync(new URL("../dist/nfx.wasm", import.meta.url));
const instantiate = WebAssembly.instantiate;
let reader, memory;
try {
    WebAssembly.instantiate = async (...args) => {
        const result = await instantiate(...args);
        memory = result.instance.exports.memory;
        return result;
    };
    reader = await createNfxMetadata({ wasmBytes });
} finally {
    WebAssembly.instantiate = instantiate;
}
const { records, file, count } = scanner();
const source = new Blob([file]);
const payloads = records.map(ascii);
const invalid = records.map(ascii);
invalid.at(-1)[invalid.at(-1).length - 9] = 0;
const payloadBytes = payloads.reduce((n, p) => n + p.length, 0);
const times = { inspect: [], select: [], decode: [] };
const selection = { segment: 1, attachment: 1, maxBytes: payloadBytes };
const first = await reader.inspectNitf(source);
const kept = await reader.readSensrb(source, selection);
assert.ok(first.bytesRead < 1500);
verifyScale(kept, count);

async function measure(log) {
    const a = performance.now();
    const info = await reader.inspectNitf(source, { maxBytes: first.bytesRead });
    const b = performance.now();
    const selected = await reader.readSensrb(source, selection);
    const c = performance.now();
    const detached = reader.decodeSensrb(payloads);
    const d = performance.now();
    assert.deepEqual(info, first);
    assert.equal(selected.audit.bytesRead, payloadBytes);
    verifyScale(selected, count);
    verifyScale(detached, count);
    assert.throws(() => reader.decodeSensrb(invalid), { code: "InvalidPayload", record: 12 });
    assert.equal(reader.decodeSensrb([ascii(minimal)]).sensor.cel, minimal.length);
    if (log) {
        times.inspect.push(b - a);
        times.select.push(c - b);
        times.decode.push(d - c);
    }
}
for (let i = 0; i < 5; ++i) await measure(false);
const before = memory.buffer.byteLength;
for (let i = 0; i < iterations; ++i) await measure(true);
const after = memory.buffer.byteLength;
verifyScale(kept, count);
const results = {};
for (const [name, values] of Object.entries(times)) {
    values.sort((a, b) => a - b);
    const quantile = f => Number(values[Math.ceil(f * values.length) - 1].toFixed(3));
    results[name] = { medianMs: quantile(0.5), p95Ms: quantile(0.95) };
}
console.log(JSON.stringify({
    version: reader.version, runtime: process.version, iterations, sourceBytes: source.size,
    inspectBytes: first.bytesRead, payloadBytes, posts: 6 * count, before, after, results,
}, null, 2));
assert.equal(after, before, "WASM pages continued growing after warm-up");
