// Hand-authored wire examples and independent expectations. No reader imports.
export const ascii = value => new TextEncoder().encode(value);
export const digits = (value, width) => String(value).padStart(width, "0");
const dash = n => "-".repeat(n);

export function general(level = 0, adjusted = false) {
    return "Y" + "TEST SENSOR".padEnd(25)
        + (adjusted ? "sensor:test".padEnd(32) : dash(32))
        + "TEST PLATFORM".padEnd(25)
        + (adjusted ? "platform:test".padEnd(32) : dash(32))
        + "Airborne  " + level + "WGS84GHAESIDEG"
        + "20260915000000000432002026091500000000043201"
        + (adjusted ? "0120260915120001.000" : "00" + dash(18));
}

export const position = "+40.0000000-105.0000000" + digits(1000, 11) + digits(0, 24);
export const reference = digits(0, 12) + dash(16) + position;
export const prefix = general() + "NNN" + reference + "NNNN";
export const minimal = prefix + "000000000000";
const tail = "00000000";
const continuation = "NNNN" + reference + "NNNN00";
const time = n => digits(n, 12);
const pair = (t, x) => time(t) + digits(x, 9);
const first = "10a0002" + pair(1, 10) + pair(2, 20);
const next = "10b0001" + pair(3, 30);
const last = "10a0002" + pair(2, 21) + pair(1, 40);
const split = [
    prefix + "0001" + first + tail,
    continuation + "02" + next + last + tail,
];

const remapped = prefix + "0003" + first + next + last + "00002"
    + "12d3.2     12d2.1     1.0000E-01"
    + "12c3.1     -----------5.0000E-01" + "000";

const sparsePoint = "Ground Points".padEnd(25) + "001" + digits(1, 8) + digits(2, 8)
    + dash(10) + dash(11) + "000000" + dash(8);
const unknown = prefix + "01" + sparsePoint + "0000000000";

export const full = general(9, true)
    + "YVisible             0000000200000003000000.2000000.300000035.3274036.4911037Y"
    + "Ymm000000.01-00000.021.000000E-082.000000E-10-3.00000E-12000000001"
    + "4.000000E-105.000000E-106.000000E-087.000000E-0820260801"
    + "YSingle Frame   00000000002000000030000000200000003"
    + digits(0, 20) + "00000001000000016"
    + [1, 0, 0, 1, 0, 0].map(n => n + ".0000000E00").join("")
    + time(0) + "000001.500000002" + position
    + "Y1" + digits(0, 29) + "Y" + digits(0, 28)
    + "Y" + [1, 0, 0, 0, 1, 0, 0, 0, 1].map(n => digits(n, 10)).join("")
    + "Y" + digits(1, 40) + "Y000000050" + digits(0, 18)
    + "01Image Center             001000001.500000002+40.000000-105.00000000000000001000"
    + "0106a0002" + time(0) + "+40.0000000" + time(1) + "+40.0010000"
    + "0110a000200000001000000010000000500000000200000003000000051"
    + "00206a        -----------2.5000E-0106a        06b        1.0000E-01"
    + "001TEST INTERNAL PARAMETER  0050002ONE  TWO  ";

const empty = {
    cetag: "SENSRB", cel: minimal.length, sensor: "TEST SENSOR", sensor_uri: "",
    platform: "TEST PLATFORM", platform_uri: "", operation_domain: "Airborne",
    content_level: 0, geodetic_system: "WGS84", geodetic_type: "G", elevation_datum: "HAE",
    length_unit: "SI", angular_unit: "DEG", start_date: "20260915", start_time: 43200,
    end_date: "20260915", end_time: 43201, generation_count: 0,
    generation_date: "", generation_time: "",
    detection: "", row_detectors: null, column_detectors: null,
    row_metric: null, column_metric: null, focal_length: null,
    row_fov: null, column_fov: null, calibrated: "", calibration_unit: "",
    principal_point_offset_x: null, principal_point_offset_y: null,
    radial_distort_1: null, radial_distort_2: null, radial_distort_3: null,
    radial_distort_limit: null, decent_distort_1: null, decent_distort_2: null,
    affinity_distort_1: null, affinity_distort_2: null, calibration_date: "",
    method: "", mode: "", row_count: null, column_count: null, row_set: null,
    column_set: null, row_rate: null, column_rate: null,
    first_pixel_row: null, first_pixel_column: null, reference_time: 0,
    reference_row: NaN, reference_column: NaN,
    latitude_or_x: 40, longitude_or_y: -105, altitude_or_z: 1000,
    sensor_x_offset: 0, sensor_y_offset: 0, sensor_z_offset: 0,
    sensor_angle_model: null, sensor_angle_1: null, sensor_angle_2: null,
    sensor_angle_3: null, platform_relative: "",
    platform_heading: null, platform_pitch: null, platform_roll: null,
    icx_north_or_x: null, icx_east_or_y: null, icx_down_or_z: null,
    icy_north_or_x: null, icy_east_or_y: null, icy_down_or_z: null,
    icz_north_or_x: null, icz_east_or_y: null, icz_down_or_z: null,
    attitude_q1: null, attitude_q2: null, attitude_q3: null, attitude_q4: null,
    velocity_north_or_x: null, velocity_east_or_y: null, velocity_down_or_z: null,
    transform_param: [], point_data: [], time_stamped_data: [],
    pixel_referenced_data: [], uncertainty_data: [], additional_parameter_data: [],
};

const series = (type, times, values) => ({
    time_stamp_type: type, time_stamp_time: times,
    time_stamp_value: { numeric: values, text: [] },
});
const sigma = (first, second, value) => ({
    uncertainty_first_type: first, uncertainty_second_type: second,
    uncertainty_value: value,
});
const timeline = [
    series("10a", [1, 2, 2, 1], [10, 20, 21, 40]),
    series("10b", [3], [30]),
];
const complete = {
    ...empty, cel: full.length, sensor_uri: "sensor:test", platform_uri: "platform:test",
    content_level: 9, generation_count: 1, generation_date: "20260915",
    generation_time: "120001.000", detection: "Visible", row_detectors: 2,
    column_detectors: 3, row_metric: 0.2, column_metric: 0.3, focal_length: 35,
    row_fov: 0.3274036, column_fov: 0.4911037, calibrated: "Y", calibration_unit: "mm",
    principal_point_offset_x: 0.01, principal_point_offset_y: -0.02,
    radial_distort_1: 1e-8, radial_distort_2: 2e-10, radial_distort_3: -3e-12,
    radial_distort_limit: 1, decent_distort_1: 4e-10, decent_distort_2: 5e-10,
    affinity_distort_1: 6e-8, affinity_distort_2: 7e-8, calibration_date: "20260801",
    method: "Single Frame", mode: "000", row_count: 2, column_count: 3,
    row_set: 2, column_set: 3, row_rate: 0, column_rate: 0, first_pixel_row: 1,
    first_pixel_column: 1, reference_row: 1.5, reference_column: 2,
    sensor_angle_model: 1, sensor_angle_1: 0, sensor_angle_2: 0, sensor_angle_3: 0,
    platform_relative: "Y", platform_heading: 0, platform_pitch: 0, platform_roll: 0,
    icx_north_or_x: 1, icx_east_or_y: 0, icx_down_or_z: 0,
    icy_north_or_x: 0, icy_east_or_y: 1, icy_down_or_z: 0,
    icz_north_or_x: 0, icz_east_or_y: 0, icz_down_or_z: 1,
    attitude_q1: 0, attitude_q2: 0, attitude_q3: 0, attitude_q4: 1,
    velocity_north_or_x: 50, velocity_east_or_y: 0, velocity_down_or_z: 0,
    transform_param: [1, 0, 0, 1, 0, 0],
    point_data: [{ point_set_type: "Image Center", p_row: [1.5], p_column: [2],
        p_latitude: [40], p_longitude: [-105], p_elevation: [0], p_range: [1000] }],
    time_stamped_data: [series("06a", [0, 1], [40, 40.001])],
    pixel_referenced_data: [{ pixel_reference_type: "10a", pixel_reference_row: [1, 2],
        pixel_reference_column: [1, 3], pixel_reference_value: { numeric: [50, 51], text: [] } }],
    uncertainty_data: [sigma("06a", "", 0.25), sigma("06a", "06b", 0.1)],
    additional_parameter_data: [{ parameter_name: "TEST INTERNAL PARAMETER",
        parameter_size: 5, parameter_value: ["ONE  ", "TWO  "] }],
};

const fill = (path, offset, length, kind = "text", record = 1) =>
    ({ path, offset, record, kind, raw: dash(length) });

const missing = [
    fill("/sensor_uri", 26, 32), fill("/platform_uri", 83, 32),
    fill("/generation_date", 186, 8), fill("/generation_time", 194, 10),
    fill("/reference_row", 219, 8, "numeric"), fill("/reference_column", 227, 8, "numeric"),
];
const group = (module, physicalRecord, physicalGroup, logicalGroup,
    firstLogicalSample, count, offset, stride) => ({
    module, physicalRecord, physicalGroup, logicalGroup,
    firstLogicalSample, count, offset, stride,
});
const ref = (uncertainty, side, originalReference, resolvedReference, offset,
    physicalGroup = null, physicalSample = null, logicalGroup = null, logicalSample = null) =>
    ({ uncertainty, side, originalReference, resolvedReference, offset, physicalRecord: 1,
        physicalGroup, physicalSample, logicalGroup, logicalSample });

function sample(name, payloads, sensor, unknowns, groups = [], references = []) {
    const records = payloads.map((s, i) => ({ record: i + 1, length: s.length, offset: 0 }));
    return {
        name, payloads, expected: {
            sensor,
            audit: {
                schemaVersion: 1, offsetKind: "payload", segment: null, attachment: null,
                bytesRead: payloads.reduce((n, s) => n + s.length, 0),
                records, unknowns, groups, references,
            },
        },
    };
}

const zero = prefix + "000000" + "003" + "06a        -----------0.00000E00"
    + "06a        06a        0.00000E00" + "06a        06b        0.00000E00" + "000";
const uncertaintyStart = remapped.indexOf("12d3.2");
const early = sample("split", split, { ...empty, cel: null, time_stamped_data: timeline }, [
    ...missing, fill("/reference_row", 16, 8, "numeric", 2),
    fill("/reference_column", 24, 8, "numeric", 2),
], [
    group(12, 1, 1, 1, 1, 2, 308, 21),
    group(12, 2, 1, 2, 1, 1, 105, 21),
    group(12, 2, 2, 1, 3, 2, 133, 21),
]);

export const cases = [
    sample("minimal", [minimal], empty, missing),
    sample("complete", [full], complete, [
        fill("/uncertainty_data/0/uncertainty_second_type", 1079, 11),
    ], [
        group(11, 1, 1, 1, 1, 1, 900, 51),
        group(12, 1, 1, 1, 1, 2, 960, 23),
        group(13, 1, 1, 1, 1, 2, 1015, 25),
        group(15, 1, 1, 1, 1, 2, 1167, 5),
    ], [
        ref(1, "first", "06a", "06a", 1068),
        ref(2, "first", "06a", "06a", 1100),
        ref(2, "second", "06b", "06b", 1111),
    ]),
    early,
    sample("zero", [zero], {
        ...empty, cel: zero.length, uncertainty_data: [
            sigma("06a", "", 1e-100), sigma("06a", "06a", 1e-100), sigma("06a", "06b", 0),
        ],
    }, [...missing, fill("/uncertainty_data/0/uncertainty_second_type", 317, 11)], [], [
        ref(1, "first", "06a", "06a", 306),
        ref(2, "first", "06a", "06a", 338),
        ref(2, "second", "06a", "06a", 349),
        ref(3, "first", "06a", "06a", 370),
        ref(3, "second", "06b", "06b", 381),
    ]),
    sample("remapped", [remapped], {
        ...empty, cel: remapped.length, time_stamped_data: timeline,
        uncertainty_data: [sigma("12d1.4", "12d2.1", 0.1), sigma("12c1.3", "", 0.5)],
    }, [...missing, fill("/uncertainty_data/1/uncertainty_second_type", uncertaintyStart + 43, 11)], [
        group(12, 1, 1, 1, 1, 2, 308, 21),
        group(12, 1, 2, 2, 1, 1, 357, 21),
        group(12, 1, 3, 1, 3, 2, 385, 21),
    ], [
        ref(1, "first", "12d3.2", "12d1.4", uncertaintyStart, 3, 2, 1, 4),
        ref(1, "second", "12d2.1", "12d2.1", uncertaintyStart + 11, 2, 1, 2, 1),
        ref(2, "first", "12c3.1", "12c1.3", uncertaintyStart + 32, 3, 1, 1, 3),
    ]),
    sample("unknown", [unknown], {
        ...empty, cel: unknown.length,
        point_data: [{ point_set_type: "Ground Points", p_row: [1], p_column: [2],
            p_latitude: [NaN], p_longitude: [NaN], p_elevation: [0], p_range: [NaN] }],
    }, [
        ...missing, fill("/point_data/0/p_latitude/0", 343, 10, "numeric"),
        fill("/point_data/0/p_longitude/0", 353, 11, "numeric"),
        fill("/point_data/0/p_range/0", 370, 8, "numeric"),
    ], [group(11, 1, 1, 1, 1, 1, 327, 51)]),
    sample("spelling", [minimal.replace("+40.0000000", "+00040.0000")], empty, missing),
    { name: "orphan", payloads: [split[1]],
        error: { code: "InvalidContinuation", record: 1, offset: 0 } },
    { name: "mismatch", payloads: [split[0], split[1].replace("+40.", "+41.")],
        error: { code: "InvalidContinuation", record: 2, offset: 32 } },
];

export const tre = (payload, tag = "SENSRB") =>
    tag.padEnd(6) + digits(payload.length, 5) + payload;

export function area(data = "", pointer = 0) {
    return data || pointer ? digits(data.length + 3, 5) + digits(pointer, 3) + data : "00000";
}

export function image(extended = "", level = 1, user = "", pointers = {}) {
    return "IMIMAGE     20260917000000" + " ".repeat(97) + "U" + " ".repeat(166)
        + "0" + " ".repeat(42) + "0000000100000001INTMONO    VIS     08R 0NC1M       N   0"
        + "0B000100010001000108" + digits(level, 3) + "00000000000001.0 "
        + area(user, pointers.user) + area(extended, pointers.extended);
}

export function container(images, {
    texts = [], des = [], user = "", extended = "", graphics = [], res = [], pointers = {},
} = {}) {
    const table = (segments, a, b) => digits(segments.length, 3)
        + segments.map(([h, data]) => digits(h.length, a) + digits(data.length, b)).join("");
    const head = "NITF02.1003BF01ORIGIN    20260917000000" + " ".repeat(80)
        + "U" + " ".repeat(166) + "00000000000\x01\x02\x03" + " ".repeat(42);
    const directory = table(images, 6, 10) + table(graphics, 4, 6) + "000" + table(texts, 4, 5)
        + table(des, 4, 9) + table(res, 4, 7)
        + area(user, pointers.user) + area(extended, pointers.extended);
    const hl = head.length + 18 + directory.length;
    const all = [...images, ...graphics, ...texts, ...des, ...res];
    const fl = all.reduce((n, [h, data]) => n + h.length + data.length, hl);
    return head + digits(fl, 12) + digits(hl, 6) + directory + all.flat().join("");
}

export const multiple = container([
    [image(tre(minimal) + split.map(s => tre(s)).join("")), "X"],
    [image(tre(full), 2), "Y"],
]);


export function descriptor(owner, item = 1) {
    const id = owner ? "TRE_OVERFLOW" : "XML_DATA_CONTENT";
    const header = "DE" + id.padEnd(25) + "01U" + " ".repeat(166);
    return header + (owner ? owner.padEnd(6) + digits(item, 3) : "") + "0000";
}

export const textHeader = (records, pointer) =>
    "TE" + " ".repeat(104) + "U" + " ".repeat(166) + "0STA" + area(records, pointer);
export const graphicHeader = (records, pointer) =>
    "SY" + " ".repeat(30) + "U" + " ".repeat(166) + "0" + " ".repeat(53) + area(records, pointer);

export const overflowFile = container([
    [image(tre(minimal), 1, tre(split[0]), { user: 2 }), "X"],
    [image("", 2, "", { extended: 4 }), "Y"],
], {
    des: [
        [descriptor(), "opaque-des"],
        [descriptor("UDID"), tre(split[1])],
        [descriptor(), "more-des"],
        [descriptor("IXSHD", 2), tre(full) + tre(minimal)],
    ],
});
