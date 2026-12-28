// Compare current MATLAB and Web behavior alongside the two frozen readers.
// Keep the hand-authored wire examples and their expectations independent.
import assert from "node:assert/strict";
import { openAsBlob, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { createNfxMetadata } from "../dist/index.js";
import { ascii, cases, multiple, overflowFile } from "./fixtures.js";
import { parity } from "./parity.js";
import { scanner } from "./scale.js";

const baselines = {
    current: { orphan: "MissingContext", mismatch: "NoncanonicalPayload" },
    "20be5fad": {
        split: "InvalidContinuation", spelling: "InvalidField",
        orphan: "MissingContext", mismatch: "InvalidContinuation",
    },
    "c1ce962": { orphan: "MissingContext", mismatch: "NoncanonicalPayload" },
};
const [revision, path, folder] = process.argv.slice(2);
assert.ok(Object.hasOwn(baselines, revision), "Expected current, 20be5fad or c1ce962 and a reference JSON file");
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
// Mirror only MATLAB's numeric fill encoding. JSON.stringify also loses
// the sign of a zero, which is observable on correlation values.
function encodeUnknowns(value) {
    if (Number.isNaN(value)) return null;
    if (Array.isArray(value)) return value.map(encodeUnknowns);
    if (value && typeof value === "object") {
        return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, encodeUnknowns(v)]));
    }
    return value;
}

function compareSensor(name, ref, { sensor, audit }) {
    const numeric = audit.unknowns.filter(x => x.kind === "numeric").map(x => x.path);
    assert.deepEqual(ref.unknowns.sort(), [...new Set(numeric)].sort(), name);
    assert.deepEqual(normalize(ref.sensor), encodeUnknowns(sensor), name);
}

for (const { name, payloads, expected, error } of cases) {
    if (error) assert.throws(() => reader.decodeSensrb(payloads.map(ascii)), error);
    else assert.deepEqual(reader.decodeSensrb(payloads.map(ascii)), expected);
    const status = codes[name] ?? "OK";
    assert.equal(actual[name].code, status, name);
    assert.equal(actual[name].ok, status === "OK");
    if (status !== "OK") continue;
    if (revision === "current") assert.equal(actual[name].replayed, true, name);
    compareSensor(name, actual[name], expected);
    console.log(revision, name, "matched all sensor fields and numeric fill locations");
}
if (revision === "current") {
    for (const { name, payloads, error } of parity) {
        const ref = actual[name];
        const decode = () => reader.decodeSensrb(payloads.map(ascii));
        if (error) {
            assert.throws(decode, { code: error }, name);
            assert.equal(ref.ok, false, name);
            assert.equal(ref.code, "InvalidMetadata", name);
            continue;
        }
        assert.equal(ref.ok, true, name);
        assert.equal(ref.code, "OK", name);
        assert.equal(ref.replayed, true, name);
        compareSensor(name, ref, decode());
    }
    console.log(revision, parity.length, "additional cases matched fields, fills, replay and rejects");
}
for (const [key, data] of [["multiple", multiple], ["overflow", overflowFile], ["scanner", scanner().file]]) {
    const accepted = revision !== "20be5fad";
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
            compareSensor([key, segment, attachment].join("/"), selection, { sensor, audit });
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
        assert.equal(audit.records.length, ref.records);
        compareSensor(name, ref, { sensor, audit });
        for (const group of sensor.time_stamped_data) posts += group.time_stamp_time.length;
        accepted++;
    }
    assert.equal(posts, revision === "20be5fad" ? 65000 : 160000);
    console.log(revision, accepted, "matching corpus selections,", posts, "posts");
}
