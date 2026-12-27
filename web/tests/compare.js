// Compare public fields from the two frozen MATLAB readers, never regenerating
// expectations from either implementation.
import assert from "node:assert/strict";
import { openAsBlob, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { createNfxMetadata } from "../dist/index.js";
import { ascii, cases, multiple, overflowFile } from "./fixtures.js";
import { scanner } from "./scale.js";

const baselines = {
    "20be5fad": {
        split: "InvalidContinuation", spelling: "InvalidField",
        orphan: "MissingContext", mismatch: "InvalidContinuation",
    },
    "c1ce962": { orphan: "MissingContext", mismatch: "NoncanonicalPayload" },
};
const [revision, path, folder] = process.argv.slice(2);
assert.ok(Object.hasOwn(baselines, revision), "Expected 20be5fad or c1ce962 and a reference JSON file");
const codes = baselines[revision];
const actual = JSON.parse(readFileSync(path, "utf8"));
const reader = await createNfxMetadata({ wasmBytes: readFileSync(new URL("../dist/nfx.wasm", import.meta.url)) });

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
for (const { name, payloads, expected, error } of cases) {
    if (error) assert.throws(() => reader.decodeSensrb(payloads.map(ascii)), error);
    else assert.deepEqual(reader.decodeSensrb(payloads.map(ascii)), expected);
    const status = codes[name] ?? "OK";
    assert.equal(actual[name].code, status, name);
    assert.equal(actual[name].ok, status === "OK");
    if (status !== "OK") continue;
    const numeric = expected.audit.unknowns.filter(x => x.kind === "numeric").map(x => x.path);
    assert.deepEqual(actual[name].unknowns.sort(), [...new Set(numeric)].sort());
    assert.deepEqual(normalize(actual[name].sensor), JSON.parse(JSON.stringify(expected.sensor)), name);
    console.log(revision, name, "matched all sensor fields and numeric fill locations");
}
for (const [key, data] of [["multiple", multiple], ["overflow", overflowFile], ["scanner", scanner().file]]) {
    const accepted = revision === "c1ce962";
    const ref = actual[key];
    assert.equal(ref.code, accepted ? "OK" : "MalformedFile");
    assert.equal(ref.ok, accepted);
    const file = new Blob([data]);
    const info = await reader.inspectNitf(file);
    if (!accepted) continue;
    assert.deepEqual(info.images.map(i => i.sensrb.length), array(ref.counts));
    for (const image of info.images) {
        const segment = image.index;
        for (const { attachment } of image.sensrb) {
            const selection = ref["s" + segment + "_a" + attachment];
            const { sensor, audit } = await reader.readSensrb(file, { segment, attachment });
            assert.equal(audit.records.length, selection.records);
            assert.deepEqual(normalize(selection.sensor), JSON.parse(JSON.stringify(sensor)));
            const fills = audit.unknowns.filter(f => f.kind === "numeric").map(f => f.path);
            assert.deepEqual(selection.unknowns.sort(), [...new Set(fills)].sort());
        }
    }
}
console.log(revision, "matched all expected diagnostics and file results");

if (folder) {
    let accepted = 0;
    let posts = 0;
    const baseline = actual.corpus;
    assert.ok(baseline && Object.keys(baseline).length === 9, "Need the nine external references");
    const m10Difference = new Set(["latitude_signed_padded", "minimal_early_split",
        "alternate_boundary", "split_2500", "split_99900"]);
    for (const [key, ref] of Object.entries(baseline)) {
        const reject = revision === "20be5fad" && m10Difference.has(key);
        assert.equal(ref.ok, !reject, key);
        assert.equal(ref.code, reject ? "MalformedFile" : "OK", key);
        const name = key.replaceAll("_", "-") + ".ntf";
        const file = await openAsBlob(resolve(folder, name));
        const { sensor, audit } = await reader.readSensrb(file, { segment: 1, attachment: 1 });
        if (!ref.ok) {
            assert.equal(revision, "20be5fad");
            console.log(revision, name, "known baseline difference", ref.code);
            continue;
        }
        const numeric = audit.unknowns.filter(x => x.kind === "numeric").map(x => x.path);
        assert.equal(audit.records.length, ref.records);
        assert.deepEqual(ref.unknowns.sort(), [...new Set(numeric)].sort(), name);
        assert.deepEqual(normalize(ref.sensor), JSON.parse(JSON.stringify(sensor)), name);
        for (const group of sensor.time_stamped_data) posts += group.time_stamp_time.length;
        accepted++;
    }
    assert.equal(posts, revision === "20be5fad" ? 65000 : 160000);
    console.log(revision, accepted, "matching corpus selections,", posts, "posts");
}
