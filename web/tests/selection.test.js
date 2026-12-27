import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import test from "node:test";
import { createNfxMetadata, NfxError } from "../dist/index.js";
import { ascii, cases, container, full, image, minimal, multiple, overflowFile, tre } from "./fixtures.js";

const wasmBytes = readFileSync(new URL("../dist/nfx.wasm", import.meta.url));
const init = () => createNfxMetadata({ wasmBytes });
const reader = await init();
const first = { segment: 1, attachment: 1 };
const split = cases.find(c => c.name === "split");
const complete = cases.find(c => c.name === "complete");

class Trace extends Blob {
    requests = [];
    slice(a, b) {
        this.requests.push([a, b]);
        return super.slice(a, b);
    }
    skipped(offset, length) {
        assert.ok(this.requests.every(([a, b]) => b <= offset || a >= offset + length),
            "Read into " + offset + " + " + length);
    }
}

function atFile(fixture, locations, segment, attachment, bytesRead) {
    const expected = structuredClone(fixture.expected);
    const base = i => locations[i - 1].offset;
    const { audit } = expected;
    Object.assign(audit, { offsetKind: "file", bytesRead, segment, attachment });
    audit.records.forEach(r => r.offset = base(r.record));
    audit.unknowns.forEach(f => f.offset += base(f.record));
    audit.groups.forEach(g => g.offset += base(g.physicalRecord));
    audit.references.forEach(r => r.offset += base(r.physicalRecord));
    return expected;
}

test("selection reads just one logical sensor across inline and DES areas", async () => {
    const file = new Trace([overflowFile]);
    const info = await reader.inspectNitf(file);
    for (const [segment, attachment, fixture] of [[1, 2, split], [2, 1, complete], [2, 2, cases[0]]]) {
        const selected = info.images[segment - 1].sensrb[attachment - 1];
        file.requests = [];
        const value = await reader.readSensrb(file, { segment, attachment });
        const charged = file.requests.reduce((n, [a, b]) => n + b - a, 0);
        assert.deepEqual(value, atFile(fixture, selected.records, segment, attachment, charged));
        for (const im of info.images) {
            file.skipped(im.dataOffset, im.dataLength);
            for (const other of im.sensrb) {
                if (other === selected) continue;
                for (const rec of other.records) {
                    const skip = im.index === segment ? 1 : 0;
                    file.skipped(rec.offset + skip, rec.length - skip);
                }
            }
        }
        for (const s of info.segments.filter(x => x.kind === "des" && x.index % 2))
            file.skipped(s.dataOffset, s.dataLength);
        await assert.rejects(reader.readSensrb(file, { segment, attachment, maxBytes: charged - 1 }),
            { code: "ResourceLimit", segment, attachment, offsetKind: "file" });
        assert.deepEqual(await reader.readSensrb(file, { segment, attachment, maxBytes: charged }), value);
    }
});

test("a warm native Blob charges just the selected bytes, independent of public mutations", async () => {
    const file = new Blob([multiple]);
    const selection = { segment: 1, attachment: 2, maxBytes: split.expected.audit.bytesRead };
    await assert.rejects(reader.readSensrb(file, selection), { code: "ResourceLimit" });
    const info = await reader.inspectNitf(file);
    const where = structuredClone(info.images[0].sensrb[1].records);
    info.images[0].sensrb[1].records[0].offset = 0;
    info.images.splice(0);
    await assert.rejects(reader.inspectNitf(file, { maxBytes: 0 }), { code: "ResourceLimit" });
    const value = await reader.readSensrb(file, selection);
    assert.deepEqual(value, atFile(split, where, 1, 2, selection.maxBytes));
    value.sensor.time_stamped_data.length = 0;
    value.audit.records[0].length = 0;
    assert.deepEqual(await reader.readSensrb(file, selection), atFile(split, where, 1, 2, selection.maxBytes));
    await assert.rejects(reader.readSensrb(file, { ...selection, maxBytes: selection.maxBytes - 1 }),
        { code: "ResourceLimit", record: 2, offset: where[1].offset, segment: 1, attachment: 2 });
    await assert.rejects(reader.readSensrb(new Blob([file]), selection), { code: "ResourceLimit" });
    await assert.rejects((await init()).readSensrb(file, selection), { code: "ResourceLimit" });
    await assert.rejects(reader.readSensrb(file, { ...selection, segment: 3 }), { code: "MissingSelection" });
    assert.equal((await reader.inspectNitf(file)).bytesRead, info.bytesRead);
});

test("boundaries survive concurrent inspection, selection and detached decoding", async () => {
    const file = new File([overflowFile], "sensor.ntf");
    const other = new File([multiple], "sensor.ntf");
    const jobs = Array.from({ length: 36 }, async (_, i) => {
        const source = i % 2 ? file : other;
        await reader.inspectNitf(source);
        const selection = { segment: 2, attachment: 1, maxBytes: full.length };
        const read = reader.readSensrb(source, selection);
        assert.deepEqual(reader.decodeSensrb(split.payloads.map(ascii)), split.expected);
        const value = await read;
        assert.deepEqual(value.sensor, complete.expected.sensor);
        assert.equal(value.audit.records[0].offset, (i % 2 ? overflowFile : multiple).indexOf(full));
        assert.equal(value.audit.bytesRead, full.length);
    });
    await Promise.all(jobs);
});

test("unselected sensor bodies are never required for a successful read", async () => {
    const broken = minimal.replace("+40.", "+99.");
    const source = new Blob([container([[image(tre(broken) + tre(full)), "X"]])]);
    const result = await reader.readSensrb(source, { segment: 1, attachment: 2 });
    assert.deepEqual(result.sensor, complete.expected.sensor);
    const inventory = await reader.inspectNitf(source);
    await assert.rejects(reader.readSensrb(source, first), {
        code: "InvalidPayload", segment: 1, attachment: 1, field: "latitude_or_x",
        offset: inventory.images[0].tres[0].offset + 235,
    });
    const unrelated = new Blob([container([[image(tre(minimal)), "X"], [image(tre("N"), 2), "Y"]])]);
    await assert.rejects(reader.inspectNitf(unrelated), { code: "InvalidContinuation", segment: 2 });
    assert.deepEqual((await reader.readSensrb(unrelated, first)).sensor, cases[0].expected.sensor);
});

test("context mismatches in overflow report absolute bytes and 1-based selections", async () => {
    const payload = split.payloads[1];
    const changed = overflowFile.replace(payload, payload.replace("+40.", "+41."));
    const file = new Blob([changed]);
    const selection = { segment: 1, attachment: 2 };
    const expected = { ...selection, code: "InvalidContinuation", record: 2, field: "latitude_or_x",
        offsetKind: "file", offset: overflowFile.indexOf(payload) + 32 };
    await assert.rejects(reader.readSensrb(file, selection), expected);
    await reader.inspectNitf(file);
    await assert.rejects(reader.readSensrb(file, selection), expected);
});

test("typed views cannot misstate lengths, detach mid-call or leak into later results", () => {
    const record = ascii(minimal);
    Object.defineProperty(record, "length", { value: 1 });
    assert.throws(() => reader.decodeSensrb([record], { maxBytes: 1 }), { code: "ResourceLimit" });
    assert.deepEqual(reader.decodeSensrb([record]), cases[0].expected);
    const list = [record];
    Object.defineProperty(list, 1, { get() {
        structuredClone(record.buffer, { transfer: [record.buffer] });
        return ascii(split.payloads[1]);
    } });
    assert.throws(() => reader.decodeSensrb(list), { code: "InvalidInput" });
    assert.deepEqual(reader.decodeSensrb([ascii(minimal)]), cases[0].expected);
});

test("explicit errors for incompatible package bytes and invalid selectors", async () => {
    const stamp = ascii(reader.version);
    const pos = wasmBytes.indexOf(stamp);
    assert.ok(pos >= 0);
    const other = new Uint8Array(wasmBytes);
    other[pos] = 57;
    await assert.rejects(createNfxMetadata({ wasmBytes: other }), { code: "InvalidModule" });
    for (const selection of [[], [first], { ...first, attachment: [1, 2] }]) {
        await assert.rejects(reader.readSensrb(new Blob([multiple]), selection), { code: "AmbiguousSelection" });
    }
    for (const index of [0, -1, 1.2, "1", null, 1e20]) {
        await assert.rejects(reader.readSensrb(new Blob([multiple]), { ...first, attachment: index }),
            e => e instanceof NfxError && e.code === (index === null ? "MissingSelection" : "InvalidInput"));
    }
});

test("inaccessible inputs yield stable diagnostics", async () => {
    const blocked = () => { throw new Error("getter unavailable"); };
    await assert.rejects(createNfxMetadata({ get wasmBytes() { blocked(); } }), { code: "InvalidInput" });
    await assert.rejects(reader.inspectNitf(Object.create(Blob.prototype)), { code: "IOError", scope: "file" });
    await assert.rejects(reader.readSensrb({ get size() { blocked(); }, slice() {} }, first),
        { code: "IOError", scope: "file", ...first });
    const file = new Blob([multiple]);
    await assert.rejects(reader.inspectNitf(file, { get maxBytes() { blocked(); } }), { code: "InvalidInput" });
    await assert.rejects(reader.readSensrb(file, { get segment() { blocked(); } }), { code: "InvalidInput" });
    const records = Object.defineProperty([], 0, { get: blocked });
    assert.throws(() => reader.decodeSensrb(records), { code: "InvalidInput" });
});
