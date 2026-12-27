// Run identical bytes through the installed WASM and a native C++17 build.
// Data files are rebuilt locally and never used as authored expectations.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { resolve } from "node:path";
import { createNfxMetadata, NfxError } from "../dist/index.js";
import { ascii, cases, container, descriptor, digits, full, graphicHeader, image,
    minimal, multiple, overflowFile, prefix, reference, textHeader, tre } from "./fixtures.js";

const output = fileURLToPath(new URL("./output/", import.meta.url));
const binary = resolve(output, "replay.bin");
const json = resolve(output, "replay.jsonl");
const tool = process.argv[2];
if (!tool) throw new Error("Pass a metadata_replay executable, --emit or --compare");
const examples = [];
const sample = (...payloads) => examples.push({ records: payloads.map(ascii) });
const file = (source, mirror = false, valid = false) => {
    const bytes = ascii(source);
    if (mirror) bytes.set([0xe9, 0xc0, 0x22, 0x5c], 39);
    examples.push({ file: bytes, valid });
};
const uint32 = n => {
    const result = Buffer.alloc(4);
    result.writeUInt32LE(n);
    return result;
};

let state = 0x1265419;
function random(bound) {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state % bound;
}

function changes(source, count, add) {
    const choices = [0, 31, 32, 43, 45, 46, 48, 49, 56, 57, 65, 69, 78, 89, 126, 127, 255];
    for (let i = 0; i < count; ++i) {
        const data = ascii(source);
        const index = random(data.length);
        data[index] = choices[random(choices.length)];
        add(data);
    }
}

function vectors() {
    const [lead, next] = cases.find(x => x.name === "split").payloads;
    for (const c of cases) sample(...c.payloads);
    sample(lead, lead);
    sample(lead, next, next.replace("+40.0000000", "+00040.0000"));
    sample(lead, next.replace("NNNN", "NNYN"));
    sample(lead, next.replace("00" + "02" + "10b", "00" + "00" + "10b"));
    sample("");
    sample(minimal + "x");
    sample(minimal.padEnd(99986, " "));
    sample(minimal.replace("+40.0000000", "+1.23456789"));
    sample(minimal.replace(reference, "-".repeat(28) + reference.slice(28)));
    sample(full.replace("06a        ", "11a1.1     "));
    sample(minimal.replace("Airborne  0", "Airborne  7"));
    sample(full.replace("20260801", "2026----"));
    sample(full.replace("20260801", "20260229"));
    sample(full.slice(0, 184) + "00" + full.slice(186));
    sample(full.slice(0, 184) + "00--------" + full.slice(194));
    sample(full.slice(0, 194) + "240000.000" + full.slice(204));
    sample(full.replace("06a        ", "11c01.1    "));
    sample(full.replace("Single Frame   ", "Pushbroom      ").replace("Airborne  9", "Airborne  8"));
    sample(full.replace("06a        ", "11c1.1     "));
    sample(full.replace("06a        ", "04k        "));
    sample(full.replace("06a        ", "13e1.1     "));
    sample(full.replace("06a        ", "15d1.2     ").replace("TWO  ", "+0.25"));
    sample(full.replace("06a        ", "15d1.2     "));
    sample(full.replace("06a        ", "01a        "));
    sample(full.replace("2.5000E-01", "     +0.25"));
    sample(full.replace("1.0000E-01", "1.00100E00"));
    sample(full.replace("1.000000E-08", "------------"));
    sample(full.replace("1.000000E-08", "   1.0000e-8"));
    sample(full.replace("20260801", "--------"));
    sample(full.replace("mm", "px"));
    sample(minimal.replace("WGS84G", "WGS84C").replace("+40.0000000", "00000300000"));
    const extended = prefix + "000102a0001" + digits(0, 12) + "Text".padEnd(20) + "00000000";
    sample(extended);
    sample(extended.replace("02a", "11a"));
    sample(extended.replace("02a0001", "02a0000"));
    sample(prefix + "000106a0001" + digits(0, 12) + "+41.0000000" + "00000000", next);
    sample(prefix + "000106b0001" + digits(1, 12) + "-105.0000000" + "00000000", next);
    sample(prefix + "000110a0001" + digits(1, 12) + digits(0, 9) + "00000000",
        "NNNN" + reference + "NNNN000102a0001" + digits(1, 12) + "Text".padEnd(20) + "00000000");
    for (let i = 1; i < full.length; ++i) sample(full.slice(0, i));
    for (let i = 1; i < next.length; ++i) sample(lead, next.slice(0, i));
    changes(full, 2400, record => examples.push({ records: [record] }));
    changes(next, 200, record => examples.push({ records: [ascii(lead), record] }));

    file(multiple);
    file(overflowFile);
    file(multiple, true, true);
    file(container([]));
    file(container([[image(tre("N")), "X"]]));
    file(container([[image(tre("Z")), "X"]]));
    file(container([[image(tre("X", "TAG")), "Y"]]));
    file(container([[image("SENS"), "Y"]]));
    file(container([[image().replace("R 0NC", "RK0NC"), "X"]]));
    file(container([[image().replace("NC1", "NC9"), "X"]]));
    file(container([[image("", 1, "", { user: 1, extended: 1 }), "X"]], {
        des: [[descriptor("UDID"), tre(minimal)]],
    }));
    file(container([[image("", 1, "", { extended: 1 }), "X"]], {
        des: [[descriptor("IXSHD") + "x", tre(minimal)]],
    }));
    file(container([], { des: [[descriptor() + "x", "opaque"]] }));
    const extra = tre("opaque", "Z");
    const mixed = container([], {
        extended: extra, user: extra, pointers: { extended: 1 },
        graphics: [[graphicHeader(extra, 2), "graphic"]],
        texts: [[textHeader("", 3), "text"]], res: [["RE" + " ".repeat(198), "res"]],
        des: [[descriptor("XHD", 0), extra], [descriptor("SXSHD"), extra],
            [descriptor("TXSHD"), extra], [descriptor(), "opaque"]],
    });
    file(mixed, false, true);
    for (const ic of ["C3", "M5", "C8", "ME", "NC", "NM"]) {
        const header = image(tre(full)).replace("R 0NC1", "RG" + "0".repeat(60) + "2"
            + "a".repeat(160) + ic + (ic.startsWith("N") ? "" : "N001") + "000010")
            .replace("N   0", "N   200123" + "m".repeat(246) + "M       N   0".repeat(9));
        file(container([[header, "Y"]]), false, true);
    }
    for (let i = 0; i < 365; ++i) file(multiple.slice(0, i));
    for (const doc of [multiple, overflowFile, mixed])
        changes(doc, 720, bytes => examples.push({ file: bytes }));
}
vectors();
function encoded() {
    const chunks = [];
    for (const item of examples) {
        chunks.push(uint32(item.records?.length ?? 0));
        for (const data of item.records ?? [item.file]) chunks.push(uint32(data.length), data);
    }
    return Buffer.concat(chunks);
}

if (tool !== "--compare") {
    mkdirSync(output, { recursive: true });
    writeFileSync(binary, encoded());
    if (tool === "--emit") {
        console.log("Generated", examples.length, "test vectors in", binary);
        process.exit(0);
    }
    const run = spawnSync(resolve(tool), [binary, json], { stdio: "inherit" });
    if (run.error) throw run.error;
    if (run.status !== 0) throw new Error("Native replay failed");
} else {
    assert.ok(readFileSync(binary).equals(encoded()), "Regenerate vectors for this revision");
}

const reader = await createNfxMetadata({ wasmBytes: readFileSync(new URL("../dist/nfx.wasm", import.meta.url)) });
const lines = readFileSync(json, "utf8").trimEnd().split("\n");
assert.equal(lines.length, examples.length);
let successes = 0;
const plain = o => JSON.parse(JSON.stringify(o));
for (const [k, item] of examples.entries()) {
    const expected = JSON.parse(lines[k]);
    if (item.valid) assert.equal(expected.code, undefined, "Valid inventory control rejected at " + k);
    let actual;
    try {
        actual = item.file ? await reader.inspectNitf(new Blob([item.file])) : reader.decodeSensrb(item.records);
        successes++;
    } catch (e) {
        if (!(e instanceof NfxError)) throw e;
        const { code, scope, field, message, offset, record, segment } = e;
        actual = { code, scope, field, message, offset, record, segment };
    }
    assert.deepEqual(plain(actual), plain(expected), "Mismatch at test vector " + (k + 1));
}
assert.ok(successes > 0 && successes < lines.length);
console.log("Native/WASM results match,", successes, "successes and", lines.length - successes, "errors.");
