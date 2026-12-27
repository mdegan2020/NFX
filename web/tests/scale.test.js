import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createNfxMetadata } from "../dist/index.js";
import { ascii, cases, minimal } from "./fixtures.js";
import { scanner, verifyScale } from "./scale.js";

const reader = await createNfxMetadata({ wasmBytes: readFileSync(new URL("../dist/nfx.wasm", import.meta.url)) });

test("six long series stay ordered across 12 physical records, DES overflow and an adjacent leader", async () => {
    const { records, file, count } = scanner();
    const source = new Blob([file]);
    const inventory = await reader.inspectNitf(source);
    const budget = records.reduce((n, r) => n + r.length, 0);
    const [image] = inventory.images;
    assert.deepEqual(image.sensrb.map(s => s.records.length), [12, 1]);
    assert.equal(image.sensrb[0].records[0].des, null);
    assert.equal(image.sensrb[0].records.at(-1).des, 1);
    assert.ok(inventory.bytesRead < 1500);
    const query = { segment: 1, attachment: 1, maxBytes: budget };
    const value = await reader.readSensrb(source, query);
    verifyScale(value, count);
    assert.equal(value.audit.bytesRead, budget);
    assert.deepEqual(value.sensor, reader.decodeSensrb(records.map(ascii), { maxBytes: budget }).sensor);
    assert.equal(value.audit.groups.at(-1).firstLogicalSample, 2501);
    assert.equal(value.audit.groups.at(-1).logicalGroup, 6);
    assert.equal(value.audit.groups.at(-1).physicalRecord, 12);
    await assert.rejects(reader.readSensrb(source, { ...query, maxBytes: budget - 1 }),
        { code: "ResourceLimit", record: 12 });
    assert.equal((await reader.readSensrb(source,
        { ...query, attachment: 2, maxBytes: minimal.length })).audit.bytesRead, minimal.length);
    assert.equal(file.at(image.dataOffset), "Z");
    const damaged = records.map(ascii);
    damaged[11][damaged[11].length - 9] = 0;
    assert.throws(() => reader.decodeSensrb(damaged), { code: "InvalidPayload", record: 12 });
    assert.deepEqual(reader.decodeSensrb([ascii(minimal)]), cases[0].expected);
    verifyScale(value, count);
});

test("partial dates, UTC boundaries and noncanonical numeric controls", () => {
    const decode = s => reader.decodeSensrb([ascii(s)]);
    const start = (date, time) => minimal.slice(0, 140) + date + time + minimal.slice(162);
    const stamp = "00000000043200";
    for (const date of ["202-----", "20261---", "202609--", "2026091-", "20240229"]) {
        const source = start(date, stamp);
        if (date === "20261---") assert.throws(() => decode(source), { field: "end_date" });
        else assert.equal(decode(source).sensor.start_date, date);
    }
    for (const date of ["202613--", "20230229", "--------", "2026--01", "2026023-"]) {
        assert.throws(() => decode(start(date, stamp)), { field: "start_date", offset: 140 });
    }
    const day = start("20260914", "86399.99999999");
    assert.equal(decode(day).sensor.start_time, 86399.99999999);
    assert.throws(() => decode(start("20260914", "86400.00000000")), { field: "start_time" });
    assert.throws(() => decode(start("20260915", "00000000043202")), { field: "end_time" });
});
