// Run with Node 22+ from the extracted offline handoff. No npm install.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createNfxMetadata } from "./package/index.js";

const read = name => readFileSync(new URL(name, import.meta.url));
const json = name => JSON.parse(read(name));
const wasmBytes = read("package/nfx.wasm");
const reader = await createNfxMetadata({ wasmBytes });
assert.deepEqual(WebAssembly.Module.imports(new WebAssembly.Module(wasmBytes)), []);
assert.equal(reader.version, json("package/package.json").version);
assert.equal(reader.schemaVersion, 1);

function compare(actual, expected) {
    assert.deepEqual(JSON.parse(JSON.stringify(actual)), expected);
    for (const { kind, path } of actual.audit.unknowns) {
        const value = path.slice(1).split("/").reduce((owner, key) => owner[key], actual.sensor);
        if (kind === "numeric") assert.ok(Number.isNaN(value), path);
        else assert.equal(value, "");
    }
}

for (const name of ["minimal", "complete", "split", "remapped", "zero", "unknown",
                    "spelling", "mismatch", "orphan"]) {
    const item = json("fixtures/" + name + ".json");
    const records = item.payloads.map(p => read("fixtures/" + p));
    if (item.error) assert.throws(() => reader.decodeSensrb(records), item.error);
    else compare(reader.decodeSensrb(records), item.expected);
}
let total = 0;
for (const name of ["multiple", "overflow"]) {
    const { file, images } = json("fixtures/" + name + ".json");
    const blob = new Blob([read("fixtures/" + file)]);
    const info = await reader.inspectNitf(blob);
    assert.equal(info.images.length, images.length);
    for (const { segment, attachments } of images) {
        const sensors = info.images[segment - 1].sensrb;
        assert.equal(sensors.length, attachments.length);
        for (const [i, target] of attachments.entries()) {
            const { expected: sample, payloads } = json("fixtures/" + target + ".json");
            const selection = { segment, attachment: i + 1, maxBytes: sample.audit.bytesRead };
            const value = await reader.readSensrb(blob, selection);
            const records = sensors[i].records;
            assert.equal(records.length, payloads.length);
            for (const [k, loc] of records.entries()) {
                const bytes = await blob.slice(loc.offset, loc.offset + loc.length).arrayBuffer();
                assert.deepEqual(Buffer.from(bytes), read("fixtures/" + payloads[k]));
            }
            const at = i => records[i - 1].offset;
            const audit = sample.audit;
            Object.assign(audit, { segment, attachment: i + 1, offsetKind: "file" });
            for (const r of audit.records) r.offset = at(r.record);
            for (const f of audit.unknowns) f.offset += at(f.record);
            for (const g of audit.groups) g.offset += at(g.physicalRecord);
            for (const r of audit.references) r.offset += at(r.physicalRecord);
            compare(value, sample);
            total++;
        }
    }
}
const file = new Blob([read("fixtures/scanner.ntf")]);
const inventory = await reader.inspectNitf(file);
assert.deepEqual(inventory.images[0].sensrb.map(x => x.records.length), [12, 1]);
const scanner = await reader.readSensrb(file, { segment: 1, attachment: 1, maxBytes: 676559 });
assert.equal(scanner.audit.bytesRead, 676559);
assert.equal(scanner.audit.records.length, 12);
const types = ["06a", "06b", "06c", "07b", "07c", "07d"];
const groups = scanner.sensor.time_stamped_data;
assert.deepEqual(groups.map(g => g.time_stamp_type), types);
for (const [k, g] of groups.entries()) {
    assert.equal(g.time_stamp_time.length, 5000);
    assert.equal(g.time_stamp_value.numeric.length, 5000);
    for (let j = 0; j < 5000; ++j) {
        assert.equal(g.time_stamp_time[j], 1 + Math.floor(j / 2));
        assert.equal(g.time_stamp_value.numeric[j], k === 2 ? 1000 + j : (j + k) % 70);
    }
}
console.log("NFX Web", reader.version, "passed 9 detached cases,", total,
    "small file selections and a 30,000-post scanner test.");
