import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createNfxMetadata, NfxError } from "../dist/index.js";
import {
    ascii, cases, container, descriptor, digits, graphicHeader, image,
    minimal, multiple, overflowFile, textHeader, tre,
} from "./fixtures.js";

const reader = await createNfxMetadata({ wasmBytes: readFileSync(new URL("../dist/nfx.wasm", import.meta.url)) });
const inspect = (s, options) => reader.inspectNitf(new Blob([s]), options);
const replace = (s, offset, text) => s.slice(0, offset) + text + s.slice(offset + text.length);
const edited = (s, offset, text) => inspect(replace(s, offset, text));
const split = cases.find(x => x.name === "split").payloads;

class Trace extends Blob {
    ranges = [];
    slice(a, b) {
        assert.ok(Number.isSafeInteger(a) && a >= 0 && b <= this.size && a < b);
        this.ranges.push([a, b]);
        return super.slice(a, b);
    }
    arrayBuffer() { throw new Error("Unexpected full-file read"); }
    skipped(start, length) {
        assert.ok(this.ranges.every(([a, b]) => b <= start || a >= start + length),
            "Unexpected read at " + start);
    }
}

test("logical occurrences restart per image and retain physical order", async () => {
    const r = await inspect(multiple);
    assert.deepEqual(r.images.map(i => i.sensrb.map(a => a.records.length)), [[1, 2], [1]]);
    assert.deepEqual(r.images.map(i => i.sensrb.map(a => a.attachment)), [[1, 2], [1]]);
    assert.equal(r.images[1].headerOffset, r.images[0].dataOffset + 1);
    const records = r.images[0].sensrb[1].records;
    assert.deepEqual(records.map(p => multiple.slice(p.offset, p.offset + p.length)), split);
});

test("extended, user and interleaved overflow DESs join in owner order", async () => {
    const file = new Trace([overflowFile]);
    const listing = await reader.inspectNitf(file);
    assert.equal(listing.segments.length, 6);
    assert.deepEqual(listing.images.map(i => i.sensrb.map(a => a.records.length)), [[1, 2], [1, 1]]);
    assert.deepEqual(listing.images[0].tres.map(t => [t.area, t.des]),
        [["IXSHD", null], ["UDID", null], ["UDID", 2]]);
    assert.equal(listing.images[1].sensrb[0].records[0].des, 4);
    for (const segment of listing.segments) {
        if (segment.kind === "image" || segment.index % 2) {
            file.skipped(segment.dataOffset, segment.dataLength);
        }
    }
    for (const im of listing.images) {
        for (const rec of im.tres) file.skipped(rec.offset + 1, rec.length - 1);
    }
    assert.equal(listing.bytesRead, file.ranges.reduce((n, [a, b]) => n + b - a, 0));
    const { bytesRead } = listing;
    await assert.rejects(reader.inspectNitf(file, { maxBytes: bytesRead - 1 }), { code: "ResourceLimit" });
    assert.deepEqual(await reader.inspectNitf(file, { maxBytes: bytesRead }), listing);
});

test("file, graphic and text TREs, unrelated DESs and reserved extensions", async () => {
    const opaque = tre("anything", "ZZTEST");
    const file = new Trace([container([], {
        extended: opaque, user: tre("new", "SECONX"), pointers: { extended: 1 },
        graphics: [[graphicHeader(opaque, 2), "graphic"]],
        texts: [[textHeader("", 3), "text"]], res: [["RE" + " ".repeat(198), "res"]],
        des: [
            [descriptor("XHD", 0), opaque], [descriptor("SXSHD"), opaque],
            [descriptor("TXSHD"), opaque], [descriptor().slice(0, 196) + "0003ABC", "opaque"],
        ],
    })]);
    const r = await reader.inspectNitf(file);
    assert.deepEqual(r.images, []);
    assert.deepEqual(r.segments.map(s => s.kind),
        ["graphic", "text", "des", "des", "des", "des", "res"]);
    assert.deepEqual(r.tres.map(t => [t.area, t.des]), [["XHD", null], ["UDHD", null], ["XHD", 1]]);
    assert.deepEqual(r.graphics[0].tres.map(t => t.des), [null, 2]);
    assert.equal(r.texts[0].tres[0].area, "TXSHD");
    assert.equal(r.texts[0].tres[0].des, 3);
    for (const t of [...r.tres, ...r.graphics[0].tres, ...r.texts[0].tres]) {
        file.skipped(t.offset, t.length);
    }
    for (const s of r.segments) {
        if (s.kind !== "des" || s.index === 4) file.skipped(s.dataOffset, s.dataLength);
    }
});

test("comments, geographic corners, compressed or masked layouts, XBANDS and LUTs", async () => {
    for (const ic of ["C3", "C5", "M5", "C8", "ME", "NM", "NC"]) {
        const head = image(tre(minimal));
        const lut = "a".repeat(300);
        const band = "M       N   ";
        const extension = "G" + "D".repeat(60) + "9" + "c".repeat(720)
            + ic + (["NC", "NM"].includes(ic) ? "" : "----") + "000010"
            + band + "300100" + lut + (band + "0").repeat(9);
        const modified = head.slice(0, 371) + extension + head.slice(389);
        const doc = container([[modified, "X"]]);
        const source = new Trace([doc]);
        const r = await reader.inspectNitf(source);
        const entry = r.images[0];
        assert.equal(entry.ic, ic);
        assert.equal(entry.bands, 10);
        assert.equal(entry.nbpp, 8);
        assert.equal(entry.tres[0].offset, doc.indexOf(minimal));
        source.skipped(doc.indexOf(lut), lut.length);
        source.skipped(doc.indexOf("c".repeat(720)), 720);
    }
});

test("virtual sparse file keeps offsets exact above 4 GiB", async () => {
    const gap = 6234567890;
    const before = container([[image(), "X"], [image(tre(minimal), 2), "Z"]]);
    const cut = before.indexOf("XIM");
    const header = replace(replace(before, 369, digits(gap, 10)), 342, digits(before.length + gap - 1, 12));
    const source = {
        size: header.length + gap - 1,
        slice(start, end) {
            if (end <= cut) return new Blob([header.slice(start, end)]);
            assert.ok(start >= cut + gap && end < this.size);
            return new Blob([header.slice(start - gap + 1, end - gap + 1)]);
        },
    };
    const info = await reader.inspectNitf(source);
    assert.equal(info.fileLength, source.size);
    assert.equal(info.images[1].headerOffset, gap + cut);
    assert.equal(info.images[1].tres[0].offset, header.indexOf(minimal) + gap - 1);
    assert.ok(info.bytesRead < 1600);
    const value = await reader.readSensrb(source, { segment: 2, attachment: 1 });
    assert.equal(value.audit.records[0].offset, info.images[1].tres[0].offset);
    assert.equal(value.audit.unknowns[0].offset, info.images[1].tres[0].offset + 26);
});

test("rejects bad length tables, offsets and conditional lengths", async () => {
    for (const [at, value, field] of [
        [0, "NSIF01.00", "FHDR"], [342, digits(42, 12), "FL"], [354, "000040", "HL"],
        [360, "999", "NUMI"], [363, "000001", "LISH"], [369, "0000000000", "LI"],
        [369, "9999999998", "LI"], [395, "01!", "NUMS"], [398, "001", "NUMX"],
        [420, "YY", "IM"], [420 + 333, "00000000", "NROWS"], [420 + 370, "!", "PJUST"],
        [420 + 371, "!", "ICORDS"], [420 + 372, "x", "NICOM"],
        [420 + 373, "??", "IC"], [420 + 375, "0", "XBANDS"], [420 + 388, "8", "NLUTS"],
        [420 + 434, "00001", "IXSHDL"],
    ]) {
        await assert.rejects(edited(multiple, at, value),
            e => e instanceof NfxError && e.field === field && e.offsetKind === "file",
            field + " at " + at);
    }
});

test("broken ownership and overlap never attach another segment's data", async () => {
    const make = (pointer, descriptors, second = 0) => container([
        [image("", 1, "", { extended: pointer }), "X"],
        [image("", 2, "", { extended: second }), "Y"],
    ], { des: descriptors.map(h => [h, tre(minimal)]) });
    for (const [input, field] of [
        [make(2, [descriptor("IXSHD")]), "overflow"],
        [make(1, [descriptor("IXSHD")], 1), "overflow"],
        [make(1, [descriptor()]), "DESID"],
        [make(0, [descriptor("IXSHD")]), "DESID"],
        [make(1, [descriptor("IXSHD", 2)]), "DESITEM"],
        [make(1, [descriptor("UDID")]), "DESOFLW"],
        [make(1, [replace(descriptor("IXSHD"), 27, "02")]), "DESVER"],
        [make(1, [replace(descriptor("IXSHD"), 205, "1234")]), "DESSHL"],
    ]) await assert.rejects(inspect(input), { field, code: "MalformedFile" });
});

test("a continuation cannot cross an unrelated TRE or image boundary", async () => {
    const orphan = tre(split[1]);
    for (const input of [
        container([[image(tre(split[0]) + tre("?", "OPAQUE") + orphan), "X"]]),
        container([[image(tre(split[0])), "X"], [image(orphan, 2), "Y"]]),
    ]) await assert.rejects(inspect(input), { code: "InvalidContinuation", field: "general_data" });
    await assert.rejects(inspect(container([[image(tre("Z")), "X"]])), { code: "InvalidPayload" });
});

test("unknown binary payloads do not need a decoder", async () => {
    const bytes = ascii(container([[image(tre("1234", "UNKNOW") + tre(minimal)), "X"]]));
    bytes.set([255, 127, 0, 128], 857);
    const source = new Trace([bytes]);
    const info = await reader.inspectNitf(source);
    assert.equal(info.images[0].tres[0].tag, "UNKNOW");
    source.skipped(857, 4);
    assert.equal(info.images[0].sensrb.length, 1);
});


test("both overflow areas are independent even with reversed DES order", async () => {
    const opaque = name => tre("unknown", name);
    const doc = container([
        [image(opaque("A"), 1, opaque("B"), { user: 1, extended: 2 }), "X"],
    ], { des: [[descriptor("UDID"), opaque("D")], [descriptor("IXSHD"), opaque("C")]] });
    const info = await inspect(doc);
    assert.deepEqual(info.images[0].tres.map(r => r.tag.trim()), ["A", "B", "C", "D"]);
});

test("ECS-A titles survive UTF-8 JSON conversion", async () => {
    const source = ascii(multiple);
    source.set([0x41, 0x22, 0x5c, 0xe9, 0xc0], 39);
    const info = await reader.inspectNitf(new Blob([source]));
    assert.equal(info.ftitle, 'A"\\éÀ');
    source[39] = 10;
    await assert.rejects(reader.inspectNitf(new Blob([source])), { field: "FTITLE", offset: 39 });
});

test("a malformed extension cannot borrow bytes from the following image", async () => {
    const source = new Trace([container([[image("SENS"), "X"], [image(tre(minimal), 2), "Y"]])]);
    await assert.rejects(reader.inspectNitf(source), { code: "MalformedFile", field: "TRE" });
    source.skipped(420 + image("SENS").length, 1);
});


test("all temporal interleave modes share the same metadata path", async () => {
    for (const mode of "TDEFXZ") {
        const header = image(tre(minimal)).replace("0B0001", "0" + mode + "0001");
        const info = await inspect(container([[header, "XX"]]));
        assert.equal(info.images[0].sensrb.length, 1);
    }
});

test("invalid overflow length points to the directory field", async () => {
    const doc = container([[image("", 1, "", { extended: 1 }), "X"]], {
        des: [[descriptor("IXSHD") + "X", tre(minimal)]],
    });
    assert.equal(doc.slice(391, 395), "0210");
    await assert.rejects(inspect(doc), { code: "MalformedFile", field: "LDSH", offset: 391 });
});


test("reject a missing tag without excluding short padded identifiers", async () => {
    const doc = tag => container([[image(tre("X", tag) + tre(minimal)), "X"]]);
    await assert.rejects(inspect(doc("")), { field: "CETAG", code: "MalformedFile", offset: 846 });
    const valid = await inspect(doc("ABC"));
    assert.equal(valid.images[0].tres[0].tag, "ABC   ");
});
