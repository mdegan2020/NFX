// Optional external regression. Use the positive cases of a local NFX
// interop manifest. The independent manifest provides shape and codec data.
// Never slurp a file or open a pixel decoder.
import { open } from "node:fs/promises";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { dirname, resolve } from "node:path";
import { createNfxMetadata } from "../dist/index.js";

if (!process.argv[2]) throw new Error("Pass an NFX interop manifest path");
const manifest = resolve(process.argv[2]);
const list = JSON.parse(readFileSync(manifest, "utf8")).files;
const reader = await createNfxMetadata({ wasmBytes: readFileSync(new URL("../dist/nfx.wasm", import.meta.url)) });
let files = 0, images = 0, bytes = 0, sourceBytes = 0;
let sensors = 0, records = 0, posts = 0;
const decode = process.argv.includes("--decode");
for (const item of list) {
    if (item.expect === "reject") continue;
    const fd = await open(resolve(dirname(manifest), item.file), "r");
    try {
        const ranges = [];
        const source = {
            size: (await fd.stat()).size,
            slice(start, end) {
                ranges.push([start, end]);
                return {
                    async arrayBuffer() {
                        const data = new Uint8Array(end - start);
                        const r = await fd.read(data, 0, data.length, start);
                        return data.buffer.slice(0, r.bytesRead);
                    },
                };
            },
        };
        const info = await reader.inspectNitf(source);
        const skipped = (start, length) => {
            assert.ok(ranges.every(([a, b]) => b <= start || a >= start + length),
                "Read into body at " + start);
        };
        const entries = Array.isArray(item.images) ? item.images : [item.images];
        assert.equal(info.ostaid, item.ostaid);
        assert.equal(info.images.length, entries.length);
        assert.equal(info.texts.length, item.texts);
        assert.equal(info.segments.filter(x => x.kind === "des").length, item.des);
        for (const [i, entry] of entries.entries()) {
            const image = info.images[i];
            for (const key of ["iid1", "ic", "bands", "abpp", "nbpp"]) {
                assert.equal(image[key], entry[key], key);
            }
            assert.equal(image.nrows, entry.rows);
            assert.equal(image.ncols, entry.columns);
            skipped(image.dataOffset, image.dataLength);
            for (const r of image.tres) {
                const prefix = r.tag === "SENSRB" ? 1 : 0;
                skipped(r.offset + prefix, r.length - prefix);
            }
        }
        const inspectionRanges = ranges.length;
        const owners = [info, ...info.images, ...info.graphics, ...info.texts];
        const overflow = new Set(owners.flatMap(o => o.tres.map(r => r.des)));
        for (const s of info.segments) {
            if (s.kind !== "des" || !overflow.has(s.index)) skipped(s.dataOffset, s.dataLength);
        }
        assert.equal(info.bytesRead, ranges.reduce((n, [a, b]) => n + b - a, 0));
        if (decode) {
            for (const image of info.images) {
                for (const group of image.sensrb) {
                    const payloads = [];
                    for (const { offset, length } of group.records) {
                        const data = await source.slice(offset, offset + length).arrayBuffer();
                        payloads.push(new Uint8Array(data));
                    }
                    const { sensor, audit } = reader.decodeSensrb(payloads);
                    const selected = await reader.readSensrb(source, {
                        segment: image.index, attachment: group.attachment,
                    });
                    assert.deepEqual(selected.sensor, sensor);
                    assert.equal(selected.audit.records.length, group.records.length);
                    const base = n => group.records[n - 1].offset;
                    assert.deepEqual(selected.audit.records.map(r => r.offset), group.records.map(r => r.offset));
                    for (const run of audit.groups) run.offset += base(run.physicalRecord);
                    for (const fill of audit.unknowns) fill.offset += base(fill.record);
                    for (const ref of audit.references) ref.offset += base(ref.physicalRecord);
                    for (const key of ["groups", "unknowns", "references"])
                        assert.deepEqual(selected.audit[key], audit[key], key);
                    const sequences = sensor.time_stamped_data;
                    assert.equal(new Set(sequences.map(x => x.time_stamp_type)).size, sequences.length);
                    assert.equal(audit.records.length, group.records.length);
                    for (const [i, g] of sequences.entries()) {
                        let count = 0;
                        for (const run of audit.groups) {
                            if (run.module !== 12 || run.logicalGroup !== i + 1) continue;
                            assert.equal(run.firstLogicalSample, count + 1);
                            count += run.count;
                        }
                        assert.equal(count, g.time_stamp_time.length);
                        assert.equal(count, g.time_stamp_value.numeric.length + g.time_stamp_value.text.length);
                        posts += count;
                    }
                    sensors++;
                    records += audit.records.length;
                }
                skipped(image.dataOffset, image.dataLength);
            }
        }
        files++;
        images += entries.length;
        bytes += info.bytesRead;
        sourceBytes += source.size;
        console.log(item.file, info.images.length, "images,", info.bytesRead, "bytes in", inspectionRanges, "ranges");
    } catch (error) {
        console.error(item.file, error);
        process.exitCode = 1;
    } finally {
        await fd.close();
    }
}
assert.ok(files > 0);
console.log({ files, images, bytes, sourceBytes });
if (decode) console.log({ sensors, records, posts });
