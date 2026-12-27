import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { cases, image, minimal, multiple } from "./fixtures.js";

const declaration = readFileSync(new URL("../index.d.ts", import.meta.url), "utf8");
const fields = declaration.split("export interface Sensrb {")[1]
    .split("}")[0].matchAll(/^(?: +)(\w+):/gm);
const keys = Array.from(fields, m => m[1]).sort();
const at = (obj, path) => path.slice(1).split("/").reduce((v, key) => v[key], obj);

test("independent NITF fixture has valid image and file extents", () => {
    assert.equal(minimal.length, 309);
    assert.equal(image().length, 439);
    assert.equal(+multiple.slice(342, 354), multiple.length);
    assert.equal(+multiple.slice(354, 360), 420);
    assert.equal(multiple.slice(420, 422), "IM");
    assert.equal(multiple[420 + Number(multiple.slice(363, 369))], "X");
    assert.equal(multiple.at(-1), "Y");
});

for (const { name, payloads, expected, error } of cases) {
    test("contract fixture " + name, () => {
        assert.ok(payloads.every(s => s.length <= 99985 && /^[ -~]+$/.test(s)));
        if (error) {
            assert.equal(error.code, "InvalidContinuation");
            assert.ok(error.offset < payloads[error.record - 1].length);
            return;
        }
        const { sensor, audit } = expected;
        assert.equal(keys.length, 90);
        assert.deepEqual(Object.keys(sensor).sort(), keys);
        assert.equal(sensor.cel, payloads.length === 1 ? payloads[0].length : null);
        const serialized = JSON.parse(JSON.stringify(expected));
        const copy = serialized.sensor;
        const wire = structuredClone(copy);
        for (const fill of serialized.audit.unknowns) {
            const bytes = payloads[fill.record - 1].slice(fill.offset, fill.offset + fill.raw.length);
            assert.equal(bytes, fill.raw, fill.path);
            if (fill.kind === "numeric") {
                assert.equal(at(wire, fill.path), null);
                const i = fill.path.lastIndexOf("/");
                const owner = i ? at(copy, fill.path.slice(0, i)) : copy;
                owner[fill.path.slice(i + 1)] = NaN;
            } else {
                assert.equal(at(copy, fill.path), "");
            }
        }
        assert.deepEqual(copy, sensor);
        for (const location of audit.groups) {
            const { physicalRecord, offset, count, stride } = location;
            assert.ok(offset + stride * count <= payloads[physicalRecord - 1].length);
        }
        for (const item of audit.references) {
            const word = payloads[0].slice(item.offset, item.offset + 11).trim();
            assert.equal(word, item.originalReference);
            const entry = sensor.uncertainty_data[item.uncertainty - 1];
            assert.equal(entry["uncertainty_" + item.side + "_type"], item.resolvedReference);
        }
    });
}
