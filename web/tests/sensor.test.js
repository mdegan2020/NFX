import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createNfxMetadata, NfxError } from "../dist/index.js";
import { ascii, cases, digits, full, general, minimal, prefix, reference } from "./fixtures.js";

const wasmBytes = readFileSync(new URL("../dist/nfx.wasm", import.meta.url));
const reader = await createNfxMetadata({ wasmBytes });
const decode = (...payloads) => reader.decodeSensrb(payloads.map(ascii));
const split = cases.find(c => c.name === "split").payloads;
const patch = (s, i, text) => s.slice(0, i) + text + s.slice(i + text.length);
const time = (type, word, t = 1) => type + "0001" + digits(t, 12) + word;
const pixel = (type, word) => type + "0001" + digits(1, 8) + digits(2, 8) + word;
const tail = "00000000";
const join = parts => digits(parts.length, 2) + parts.join("");
const continuation = parts => "NNNN" + reference + "NNNN00" + join(parts) + tail;
const target = (a, b, number = "0.00000E00") =>
    a.padEnd(11) + (b === undefined ? "-".repeat(11) : b.padEnd(11)) + number;
const wrap = (times = [], pixels = [], refs = [], extra = "000") =>
    prefix + "00" + join(times) + join(pixels) + digits(refs.length, 3) + refs.join("") + extra;

for (const { name, payloads, expected, error } of cases) {
    test("contract payloads and full provenance, " + name, () => {
        if (error) assert.throws(() => decode(...payloads), error);
        else assert.deepEqual(decode(...payloads), expected);
    });
}

test("every cut in the complete leader and a continuation fails at the first missing byte", () => {
    for (const [head, raw] of [[[], full], [[ascii(split[0])], split[1]]]) {
        const bytes = ascii(raw);
        for (let i = 0; i < bytes.length; ++i) {
            assert.throws(() => reader.decodeSensrb([...head, bytes.subarray(0, i)]),
                { name: "NfxError", code: "InvalidPayload", record: head.length + 1, offset: i });
        }
    }
});

test("early breaks can carry all time samples past the first physical record", () => {
    const first = continuation([time("10a", "000000001"), time("10b", "000000002")]);
    const next = continuation([time("10b", "000000003"), time("10a", "000000004")])
        .replace("+40.0000000", "+00040.0000");
    const { sensor, audit } = decode(minimal, first, next);
    assert.deepEqual(sensor.time_stamped_data.map(g => g.time_stamp_value.numeric), [[1, 4], [2, 3]]);
    assert.deepEqual(audit.groups.map(g => [g.physicalRecord, g.logicalGroup, g.firstLogicalSample]),
        [[2, 1, 1], [2, 2, 1], [3, 2, 2], [3, 1, 2]]);
    assert.equal(audit.unknowns.filter(f => f.path === "/reference_row").length, 3);
});

test("strict record boundaries, context and anchor state", () => {
    assert.throws(() => decode(minimal, minimal), { code: "AmbiguousSelection", record: 2, offset: 0 });
    const extra = split[1];
    for (const [offset, value] of [
        [1, "Y"], [2, "Y"], [3, "Y"], [4, digits(5, 12)], [16, digits(2, 8)],
        [90, "Y"], [94, "01"], [96, "00"], [extra.length - 8, "01"],
        [extra.length - 6, "001"], [extra.length - 3, "001"],
    ]) {
        assert.throws(() => decode(minimal, patch(extra, offset, value)),
            { code: "InvalidContinuation", record: 2, offset });
    }
    const conflict = wrap([time("06a", "+41.0000000", 0)]);
    assert.throws(() => decode(conflict, extra), { code: "InvalidContinuation", offset: 32 });
    const same = continuation([time("06a", "+40.0000000", 0)]);
    assert.equal(decode(conflict, same, extra).sensor.time_stamped_data.length, 3);
    const pixelAnchor = wrap([], [pixel("06b", "-106.0000000")])
        .replace("-".repeat(16) + "+40.", digits(1, 8) + digits(2, 8) + "+40.");
    assert.throws(() => decode(pixelAnchor, patch(extra, 16, digits(1, 8) + digits(2, 8))), { code: "InvalidContinuation", offset: 43 });
    assert.throws(() => decode(minimal, extra + "X"), { code: "InvalidPayload", offset: extra.length });
});

test("individual pixel groups and padded text rows keep physical order", () => {
    const rows = ["02a", "04a", "03l", "02a"];
    const values = ["IR".padEnd(20), "Pushbroom".padEnd(15), "2026----", "RGB".padEnd(20)];
    const data = rows.map((t, i) => time(t, values[i]));
    const pixels = rows.map((t, i) => pixel(t, values[i]));
    const { sensor } = decode(wrap(data, pixels, [target("12c4.1", "13c2.1")]));
    assert.deepEqual(sensor.time_stamped_data[0].time_stamp_value,
        { numeric: [], text: [values[0], values[3]] });
    assert.deepEqual(sensor.pixel_referenced_data.map(x => x.pixel_reference_value.text[0]), values);
    assert.equal(sensor.uncertainty_data[0].uncertainty_first_type, "12c1.2");
    for (const ref of ["12d2.1", "13e3.1"]) {
        assert.throws(() => decode(wrap(data, pixels, [target(ref)])), { code: "InvalidReference" });
    }
});

test("every eligible indexed field works in both dynamic modules", () => {
    // Independent width matrix from the Appendix Z field layouts.
    const special = {
        "02a": "Detector", "02i": "Y", "03a": "px", "03l": "20240229", "04a": "Single MIDSI",
        "04b": "007", "04k": "8", "06a": "+00040.0000", "06b": "-000077.0333", "07e": "N",
    };
    const layouts = [
        [20, 8, 8, 8, 8, 8, 8, 8, 1],
        [2, 9, 9, 12, 12, 12, 9, 12, 12, 12, 12, 8],
        [15, 3, 8, 8, 8, 8, 10, 10, 8, 8, 1, 12, 12, 12, 12, 12, 12, 12, 12],
        [12, 8, 8], [11, 12, 11, 8, 8, 8], [1, 10, 9, 10, 1, 9, 9, 10],
        Array(9).fill(10), Array(4).fill(10), [9, 9, 9],
    ];
    const samples = layouts.flatMap((widths, i) => widths.map((width, j) => {
        const id = digits(i + 2, 2) + String.fromCharCode(97 + j);
        return [id, special[id]?.padEnd(width) ?? digits(1, width)];
    }));
    const { sensor } = decode(wrap(samples.map(s => time(...s)), samples.map(s => pixel(...s))));
    const check = (group, [type, raw]) => {
        const item = group.pixel_reference_value ?? group.time_stamp_value;
        assert.equal(group.time_stamp_type ?? group.pixel_reference_type, type);
        const text = ["02a", "02i", "03a", "03l", "04a", "04b", "07e"].includes(type);
        assert.deepEqual(item.numeric, text ? [] : [Number(raw)]);
        assert.deepEqual(item.text, text ? [raw] : []);
    };
    for (const [i, sample] of samples.entries()) {
        check(sensor.time_stamped_data[i], sample);
        check(sensor.pixel_referenced_data[i], sample);
    }
});

test("alternate numeric forms retain precision and obey the active units", () => {
    const changed = patch(patch(patch(full, 303, "   1.0000e-8"), 492, "  +001.00e+0"), 1090, "     +0.25");
    assert.deepEqual(decode(changed), decode(full));
    for (const bad of ["------------", " 1.0000E+000", " 1.00 E+0001", "0.1000000E01",
        " 1000000E-06", "1.00000E+0 0", "00000001.00 ", "1.23456789E1", "1.2345678E-8"]) {
        assert.throws(() => decode(patch(full, 492, bad)),
            { code: "InvalidPayload", field: "transform_param", offset: 492 });
    }
    const cartesian = wrap([time("06a", digits(240, 11))])
        .replace("84G", "84C").replace("+40.0000000", "00000000240");
    assert.equal(decode(cartesian).sensor.latitude_or_x, 240);
    assert.throws(() => decode(cartesian.replace("84C", "84G")), { code: "InvalidPayload" });
    for (const [unit, a, b] of [["DEG", 180, 90], ["SMC", 1, 0.5], ["RAD", 3.14159265, 1.5707963]]) {
        const s = wrap([time("07b", digits(a, 10)), time("07c", digits(b, 9))]).replace("DEG", unit);
        assert.equal(decode(s).sensor.time_stamped_data[1].time_stamp_value.numeric[0], b);
        assert.throws(() => decode(wrap([time("07b", digits(a + 0.1, 10))]).replace("DEG", unit)),
            { code: "InvalidPayload", field: "sensor_angle_1" });
    }
});

test("uncertainties keep both sides, including non-series loops and additional rows", () => {
    const data = "001" + "VALUES".padEnd(25) + "0070004" + "A      " + "  -1e-3" + "       " + "B\\\"    ";
    const sample = decode(wrap([], [pixel("10a", digits(2, 9))],
        [target("13e1.1", "15d1.2", "-1.0000E00"), target("13d1.1", "13d1.1")], data));
    const { sensor, audit } = sample;
    assert.deepEqual(sensor.additional_parameter_data[0].parameter_value,
        ["A      ", "  -1e-3", "       ", "B\\\"    "]);
    assert.deepEqual(sensor.uncertainty_data.map(x => x.uncertainty_value), [-1, 1e-100]);
    assert.deepEqual(audit.references.map(r => r.originalReference),
        ["13e1.1", "15d1.2", "13d1.1", "13d1.1"]);
    assert.throws(() => decode(patch(full, 1068, "04k")),
        { code: "InvalidReference", offset: 1068 });
    const changing = patch(patch(full, 1068, "11e1.1     "), 1100, "04q        ");
    assert.equal(decode(changing).audit.references[0].physicalSample, 1);
    assert.throws(() => decode(patch(changing, 916, "-".repeat(10))),
        { code: "InvalidReference", offset: 1068 });
    assert.throws(() => decode(patch(changing, 1100, "04r")),
        { code: "InvalidReference", offset: 1100 });
    for (const ref of ["15d1.1", "15d1.3", "15d2.2", "05b", "04k", "02a", "12c1", "12c1.0",
        "12d1.1.2", "11c.-1", "13c1.1", "99a", "1", "", "06a1.1"]) {
        assert.throws(() => decode(wrap([], [], [target("06a", ref)], data)),
            { code: "InvalidReference", field: "uncertainty_second_type", offset: 317 });
    }
    const first = wrap([time("10a", digits(3, 9))], [], [target("12d1.2")]);
    assert.throws(() => decode(first, split[1]), { code: "InvalidReference", record: 1 });
    for (const entry of [target("06a", "06a", "-1.0000E00"), target("06a", "06b", "1.00001E00")]) {
        assert.throws(() => decode(wrap([], [], [entry])), { code: "InvalidPayload", offset: 328 });
    }
});

test("static fills stay distinct from omitted fields, blanks and zero", () => {
    const value = patch(patch(patch(full, 241, "-".repeat(8)), 303, "-".repeat(12)), 396, "-".repeat(8));
    const { sensor, audit } = decode(value);
    assert.ok(Number.isNaN(sensor.row_metric) && Number.isNaN(sensor.radial_distort_1));
    assert.equal(sensor.calibration_date, "");
    assert.deepEqual(audit.unknowns.slice(0, 3).map(x => [x.path, x.offset, x.kind]),
        [["/row_metric", 241, "numeric"], ["/radial_distort_1", 303, "numeric"],
            ["/calibration_date", 396, "text"]]);
    assert.equal(sensor.column_rate, 0);
    assert.equal(decode(minimal).sensor.row_metric, null);
    assert.equal(decode(patch(full, 396, "2024----")).sensor.calibration_date, "2024----");
});

test("unadjusted data permits a generation date and time or independent fills", () => {
    const unadjusted = patch(full, 184, "00");
    const { sensor, audit } = decode(unadjusted);
    assert.equal(sensor.generation_count, 0);
    assert.equal(sensor.generation_date, "20260915");
    assert.equal(sensor.generation_time, "120001.000");
    assert.ok(!audit.unknowns.some(item => item.path.startsWith("/generation_")));
    for (const [at, field, width, invalid] of [
        [186, "generation_date", 8, "20260229"], [194, "generation_time", 10, "240000.000"],
    ]) {
        const fill = "-".repeat(width);
        const partial = decode(patch(unadjusted, at, fill));
        assert.equal(partial.sensor[field], "");
        assert.deepEqual(partial.audit.unknowns.filter(item => item.path.startsWith("/generation_")),
            [{ path: "/" + field, kind: "text", record: 1, offset: at, raw: fill }]);
        const error = { code: "InvalidPayload", record: 1, field, offset: at };
        assert.throws(() => decode(patch(full, at, fill)), error);
        assert.throws(() => decode(patch(full, at, invalid)), error);
        assert.throws(() => decode(patch(unadjusted, at, invalid)), error);
    }
});

test("content requirements admit level-8 scanners without velocity", () => {
    for (const method of ["Pushbroom", "Whiskbroom", "Multi-Frame", "Multi-MIDSI"]) {
        const withVelocity = full.replace("Single Frame   ", method.padEnd(15));
        const none = withVelocity.slice(0, 842) + "N" + withVelocity.slice(870);
        assert.equal(decode(withVelocity).sensor.velocity_north_or_x, 50);
        assert.throws(() => decode(none), { code: "InvalidPayload", field: "content_level" });
        const eight = patch(none, 125, "8");
        if (method.startsWith("Multi")) {
            assert.throws(() => decode(eight), { code: "InvalidPayload", offset: 125 });
        } else {
            assert.equal(decode(eight).sensor.velocity_north_or_x, null);
        }
    }
    for (let level = 1; level <= 9; ++level) {
        assert.throws(() => decode(general(level) + minimal.slice(204)), { code: "InvalidPayload", offset: 125 });
    }
    // Structural decoding leaves the physical suitability of an orientation to the caller.
    assert.equal(decode(patch(full, 802, digits(1, 10))).sensor.attitude_q1, 1);
});

test("semantic errors identify fields across all modules", () => {
    for (const [at, word, field] of [
        [225, "00000000", "row_detectors"], [241, "00000000", "row_metric"],
        [281, "X", "calibrated"], [283, "ft", "calibration_unit"], [396, "20230229", "calibration_date"],
        [405, "Not A Method", "method"], [420, "+00", "mode"], [439, "00000001", "row_set"],
        [475, "00000003", "first_pixel_row"], [491, "7", "transform_count"],
        [564, "-".repeat(28), "reference_time"], [651, "4", "sensor_angle_model"],
        [682, "-".repeat(9), "platform_heading"], [711, digits(2, 10), "icx_north_or_x"],
        [802, digits(2, 10), "attitude_q1"], [843, " ", "velocity_north_or_x"],
        [872, "No", "point_set_type"], [897, "000", "point_count"], [943, "00000000", "p_range"],
        [953, "99a", "time_stamp_type"], [956, "0000", "time_stamp_count"],
        [1008, "11c", "pixel_reference_type"], [1011, "0000", "pixel_reference_count"],
        [1135, " ".repeat(25), "parameter_name"], [1160, "000", "parameter_size"],
        [1163, "0000", "parameter_count"],
    ]) {
        assert.throws(() => decode(patch(full, at, word)), { code: "InvalidPayload", offset: at, field });
    }
    for (const [type, word] of [
        ["03l", "--------"], ["02d", "--------"], ["02i", "-"], ["06c", "-----------"],
        ["04k", "1"], ["04k", "3"], ["04g", " 000000000"], ["04a", " ".repeat(15)],
    ]) {
        assert.throws(() => decode(wrap([time(type, word)])), { code: "InvalidPayload", offset: 320 });
    }
});

test("maximum legal payload, count bounds and fixed-width additional data", () => {
    const group = (n, width) => "TEST".padEnd(25) + digits(width, 3) + digits(n, 4) + "A".repeat(n * width);
    const large = wrap([], [], [], "002" + group(99, 999) + group(1, 711));
    assert.equal(large.length, 99985);
    const result = decode(large);
    assert.equal(result.sensor.additional_parameter_data[0].parameter_value[98].length, 999);
    assert.throws(() => decode(large + "X"), { code: "InvalidPayload", record: 1, offset: 0 });
    assert.throws(() => decode(patch(large, 337, "9999")),
        e => e instanceof NfxError && e.code === "InvalidPayload" && e.offset === large.length);
});

test("all encoded numeric scalar and loop targets can be audited together", () => {
    const letters = { "02": "bcdefgh", "03": "bcdefghijk", "04": "cdefghijlmnopq",
        "05": "abc", "06": "abcdef", "07": "abcdfgh", "08": "abcdefghi", "09": "abcd", "10": "abc" };
    const ids = Object.entries(letters).flatMap(([module, fields]) => [...fields].map(f => module + f));
    const loop = ["11c", "11d", "11e", "11f", "11g", "11h", "12c", "12d", "13c", "13d", "13e"];
    ids.push(...loop.map(id => id + "1.1"));
    const payload = full.slice(0, 1065) + digits(ids.length, 3)
        + ids.map(id => target(id)).join("") + full.slice(1132);
    const { sensor, audit } = decode(payload);
    assert.deepEqual(sensor.uncertainty_data.map(x => x.uncertainty_first_type), ids);
    assert.deepEqual(audit.references.map(x => x.originalReference), ids);
    for (const ref of audit.references) {
        assert.equal(payload.slice(ref.offset, ref.offset + 11).trimEnd(), ref.originalReference);
    }
});

test("padded loop counters keep original tokens and resolve to numeric targets", () => {
    // STDI-0002 Vol. 1 Appendix Z, Z.4.8.2, permits leading zeros.
    const input = patch(full, 1068, "11c01.1    11c1.001   0.00000E00");
    const { sensor, audit } = decode(input);
    assert.equal(sensor.uncertainty_data[0].uncertainty_value, 1e-100);
    assert.deepEqual(audit.references.slice(0, 2).map(r => [r.originalReference, r.resolvedReference]),
        [["11c01.1", "11c1.1"], ["11c1.001", "11c1.1"]]);
    const raw = cases.find(c => c.name === "remapped").payloads[0];
    const repeated = decode(raw.replace("12d3.2     ", "12d03.0002 "));
    assert.equal(repeated.audit.references[0].originalReference, "12d03.0002");
    assert.equal(repeated.audit.references[0].resolvedReference, "12d1.4");
    assert.equal(repeated.sensor.uncertainty_data[0].uncertainty_first_type, "12d1.4");
});
