import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
import { Worker } from "node:worker_threads";
import { once } from "node:events";
import { createNfxMetadata, NfxError } from "../dist/index.js";
import { ascii, cases, container, image, minimal, tre } from "./fixtures.js";

const wasmBytes = readFileSync(new URL("../dist/nfx.wasm", import.meta.url));
const reader = await createNfxMetadata({ wasmBytes });
const file = new Blob([container([[image(tre(minimal)), "X"]])]);
const selection = { segment: 1, attachment: 1 };
const failure = code => e => e instanceof NfxError && e.code === code;

test("offline factory takes byte views and rejects incompatible modules", async () => {
    const wasm = new WebAssembly.Module(wasmBytes);
    assert.deepEqual(WebAssembly.Module.imports(wasm), []);
    const copy = await createNfxMetadata({ wasmBytes: Uint8Array.from(wasmBytes).buffer });
    assert.equal(copy.schemaVersion, 1);
    await assert.rejects(createNfxMetadata(null), failure("InvalidInput"));
    await assert.rejects(createNfxMetadata({ wasmBytes: ascii("incorrect") }), failure("InvalidModule"));
    await assert.rejects(createNfxMetadata({
        wasmBytes: Uint8Array.of(0, 97, 115, 109, 1, 0, 0, 0),
    }), failure("InvalidModule"));
});

test("standalone ES module executes in an isolated worker with fetch disabled", async () => {
    const url = new URL("../dist/index.js", import.meta.url);
    const worker = new Worker(`
        const { parentPort } = require("node:worker_threads");
        globalThis.fetch = () => { throw new Error("no network"); };
        parentPort.on("message", async ({ wasmBytes, file }) => {
            const { createNfxMetadata } = await import(${JSON.stringify(url.href)});
            const reader = await createNfxMetadata({ wasmBytes });
            const result = await reader.readSensrb(file, { segment: 1, attachment: 1 });
            parentPort.postMessage(result.sensor);
        });
    `, { eval: true });
    try {
        const response = once(worker, "message");
        worker.postMessage({ wasmBytes, file });
        assert.deepEqual((await response)[0], cases[0].expected.sensor);
    } finally {
        await worker.terminate();
    }
});

test("view origins, unknowns and numbers survive detached decoding and reuse", () => {
    const raw = ascii("start" + minimal + "end");
    const view = raw.subarray(5, -3);
    const first = reader.decodeSensrb([view], { maxBytes: view.length });
    assert.deepEqual(first, cases[0].expected);
    assert.deepEqual(reader.decodeSensrb([ascii(cases.find(x => x.name === "spelling").payloads[0])]),
        cases[0].expected);
    view.fill(0);
    const large = ascii(minimal.padEnd(99985));
    assert.throws(() => reader.decodeSensrb([large]), { code: "InvalidPayload", offset: 309 });
    for (let i = 0; i < 20; ++i) {
        const sensor = reader.decodeSensrb([ascii(minimal)]).sensor;
        sensor.sensor = "updated";
    }
    assert.deepEqual(first, cases[0].expected);
});

test("bounded ranges stop before pixels and report exact file locations", async () => {
    const ranges = [];
    class Trace extends Blob {
        slice(a, b) { ranges.push([a, b]); return super.slice(a, b); }
        arrayBuffer() { throw new Error("Never read the entire Blob"); }
    }
    const source = new Trace([file]);
    const info = await reader.inspectNitf(source);
    const record = info.images[0].sensrb[0].records[0];
    assert.equal(record.offset, 857);
    assert.equal(record.length, 309);
    assert.ok(ranges.every(([, end]) => end <= record.offset + 1));
    assert.equal(info.bytesRead, ranges.reduce((n, [a, b]) => n + b - a, 0));
    ranges.length = 0;
    const { sensor, audit } = await reader.readSensrb(source, selection);
    assert.deepEqual(sensor, cases[0].expected.sensor);
    assert.equal(audit.records[0].offset, 857);
    assert.equal(audit.unknowns[0].offset, 857 + 26);
    assert.ok(ranges.every(([, end]) => end <= file.size - 1));
    assert.equal(audit.bytesRead, ranges.reduce((n, [a, b]) => n + b - a, 0));
});

test("budgets are per call including the selection scan", async () => {
    const payloads = [ascii(minimal)];
    for (const maxBytes of [-1, 0.5, NaN, Infinity]) {
        assert.throws(() => reader.decodeSensrb(payloads, { maxBytes }), failure("InvalidInput"));
    }
    assert.throws(() => reader.decodeSensrb(payloads, { maxBytes: 308 }), failure("ResourceLimit"));
    await assert.rejects(reader.inspectNitf(file, { maxBytes: 0 }), failure("ResourceLimit"));
    const { bytesRead } = (await reader.readSensrb(file, selection)).audit;
    await assert.rejects(reader.readSensrb(file, { ...selection, maxBytes: bytesRead - 1 }),
        failure("ResourceLimit"));
    assert.ok(await reader.readSensrb(file, { ...selection, maxBytes: bytesRead }));
});

test("argument, missing occurrence, explicit ambiguity and I/O diagnostics", async () => {
    await assert.rejects(reader.inspectNitf(null), failure("InvalidInput"));
    await assert.rejects(reader.readSensrb(file), failure("MissingSelection"));
    await assert.rejects(reader.readSensrb(file, { segment: 1 }), failure("MissingSelection"));
    await assert.rejects(reader.readSensrb(file, { segment: 0, attachment: 1 }), failure("InvalidInput"));
    await assert.rejects(reader.readSensrb(file, { segment: [1], attachment: 1 }), failure("AmbiguousSelection"));
    await assert.rejects(reader.readSensrb(file, { segment: 1, attachment: 2 }), failure("MissingSelection"));
    await assert.rejects(reader.inspectNitf({ size: 999, slice: () => new Blob() }), failure("IOError"));
    await assert.rejects(reader.inspectNitf({ size: 999, slice() { throw new Error(); } }), failure("IOError"));
    for (const bad of [[], undefined, [123], ascii(minimal), [minimal]]) {
        assert.throws(() => reader.decodeSensrb(bad), failure("InvalidInput"));
    }
    assert.throws(() => reader.decodeSensrb([ascii(tre(minimal))]), failure("InvalidPayload"));
});

test("concurrent reads isolate scan state and field errors report absolute offsets", async () => {
    const other = new Blob([container([[image(tre(minimal.replace("TEST SENSOR", "NEW  SENSOR"))), "Y"]])]);
    const [a, b] = await Promise.all([file, other].map(f => reader.readSensrb(f, selection)));
    assert.equal(a.sensor.sensor, "TEST SENSOR");
    assert.equal(b.sensor.sensor, "NEW  SENSOR");
    const bad = minimal.replace("+40.", "+99.");
    assert.throws(() => reader.decodeSensrb([ascii(bad)]), {
        code: "InvalidPayload", field: "latitude_or_x", record: 1, offsetKind: "payload", offset: 235,
    });
    await assert.rejects(reader.readSensrb(new Blob([container([[image(tre(bad)), "Z"]])]), selection), {
        code: "InvalidPayload", field: "latitude_or_x", record: 1, offsetKind: "file", offset: 857 + 235,
        segment: 1, attachment: 1,
    });
});

test("all minimal record cuts fail explicitly", () => {
    const raw = ascii(minimal);
    for (let k = 0; k < raw.length; ++k) {
        assert.throws(() => reader.decodeSensrb([raw.subarray(0, k)]),
            e => e instanceof NfxError && e.code === "InvalidPayload" && e.offset === k);
    }
});


test("invalid alternate coordinate precision and partial URI fills", () => {
    for (const [from, to] of [
        ["+40.0000000", "+1.23456789"],
        ["-105.0000000", "-12.34567891"],
        ["-".repeat(32), "-".padEnd(32)],
    ]) {
        assert.throws(() => reader.decodeSensrb([ascii(minimal.replace(from, to))]),
            failure("InvalidPayload"));
    }
    const same = minimal.replace("+40.0000000", "+1.23456780");
    assert.equal(reader.decodeSensrb([ascii(same)]).sensor.latitude_or_x, 1.2345678);
});

test("malformed fields identify their own start offsets", async () => {
    const bad = ascii(minimal);
    bad[308] = 120;
    assert.throws(() => reader.decodeSensrb([bad]), { field: "additional_parameter_data", offset: 306 });
    const wrong = new Uint8Array(await file.arrayBuffer());
    wrong[403] = 120;
    await assert.rejects(reader.inspectNitf(new Blob([wrong])), { field: "XHDL", offset: 399 });
});


test("envelope overrun, orphan and encryption errors remain distinct", async () => {
    for (const [offset, replacement, field, code] of [
        [852, "00310", "CEL", "MalformedFile"],
        [857, "N", "general_data", "InvalidContinuation"],
        [694, "1", "ENCRYP", "UnsupportedFeature"],
        [296, "1", "ENCRYP", "UnsupportedFeature"],
    ]) {
        const bytes = new Uint8Array(await file.arrayBuffer());
        bytes.set(ascii(replacement), offset);
        await assert.rejects(reader.inspectNitf(new Blob([bytes])), {
            code, offset, field, offsetKind: "file",
        });
    }
});


test("accept byte views from another realm without accepting wider elements", async () => {
    const foreign = runInNewContext(
        "({ bytes: new Uint8Array(bytes), wasmBytes: new Uint8Array(wasm).buffer })",
        { bytes: ascii(minimal), wasm: wasmBytes });
    const local = await createNfxMetadata(foreign);
    assert.deepEqual(local.decodeSensrb([foreign.bytes]), cases[0].expected);
    const words = new Uint16Array(309);
    Object.defineProperty(words, Symbol.toStringTag, { value: "Uint8Array" });
    assert.throws(() => local.decodeSensrb([words]), failure("InvalidInput"));
});
