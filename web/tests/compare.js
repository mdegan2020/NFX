// Compare public fields from the two frozen MATLAB readers, never regenerating
// expectations from either implementation.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { cases } from "./fixtures.js";

const baselines = {
    "20be5fad": {
        split: "InvalidContinuation", spelling: "InvalidField",
        orphan: "MissingContext", mismatch: "InvalidContinuation", multiple: "MalformedFile",
    },
    "c1ce962": { orphan: "MissingContext", mismatch: "NoncanonicalPayload" },
};
const [revision, path] = process.argv.slice(2);
assert.ok(Object.hasOwn(baselines, revision), "Expected 20be5fad or c1ce962 and a reference JSON file");
const codes = baselines[revision];
const actual = JSON.parse(readFileSync(path, "utf8"));

// MATLAB's jsonencode flattens singleton vectors and struct arrays.
const array = v => Array.isArray(v) ? v : [v];
function normalize(s) {
    for (const key of Object.keys(s).filter(key => key.endsWith("_data"))) {
        s[key] = array(s[key]);
    }
    for (const group of s.point_data) {
        for (const key of Object.keys(group).filter(k => k.startsWith("p_"))) {
            group[key] = array(group[key]);
        }
    }
    for (const group of s.time_stamped_data.concat(s.pixel_referenced_data)) {
        const values = group.time_stamp_value ?? group.pixel_reference_value;
        values.numeric = array(values.numeric);
        values.text = values.text === "" ? [] : array(values.text);
        for (const key of ["time_stamp_time", "pixel_reference_row", "pixel_reference_column"]) {
            if (key in group) group[key] = array(group[key]);
        }
    }
    for (const group of s.additional_parameter_data) group.parameter_value = array(group.parameter_value);
    return s;
}
for (const { name, expected } of cases) {
    const status = codes[name] ?? "OK";
    assert.equal(actual[name].code, status, name);
    assert.equal(actual[name].ok, status === "OK");
    if (status !== "OK") continue;
    const numeric = expected.audit.unknowns.filter(x => x.kind === "numeric").map(x => x.path);
    assert.deepEqual(actual[name].unknowns.sort(), [...new Set(numeric)].sort());
    assert.deepEqual(normalize(actual[name].sensor), JSON.parse(JSON.stringify(expected.sensor)), name);
    console.log(revision, name, "matched all sensor fields and numeric fill locations");
}
assert.equal(actual.multiple.code, codes.multiple ?? "OK");
if (!codes.multiple) assert.deepEqual(actual.multiple.counts, [2, 1]);
console.log(revision, "matched all expected diagnostics and file results");
