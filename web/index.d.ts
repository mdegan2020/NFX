/** Offline reader. The caller supplies the complete module bytes. */
export function createNfxMetadata(options: {
    wasmBytes: Uint8Array | ArrayBuffer;
}): Promise<NfxMetadata>;

export interface Budget {
    /** Maximum requested source bytes for this operation, including indexing. */
    maxBytes?: number;
}

export interface Selection extends Budget {
    /** One-based image number in file order. */
    segment: number;
    /** One-based logical SENSRB occurrence on the selected image. */
    attachment: number;
}

export interface NfxMetadata {
    readonly version: string;
    readonly schemaVersion: 1;
    inspectNitf(file: Blob, options?: Budget): Promise<NitfInfo>;
    readSensrb(file: Blob, selection: Selection): Promise<SensrbResult>;
    /** One attachment, ordered payloads only. Omit each 11-byte TRE envelope. */
    decodeSensrb(records: readonly Uint8Array[], options?: Budget): SensrbResult;
}

export type ErrorCode = "InvalidInput" | "InvalidModule" | "IOError" | "ResourceLimit"
    | "MalformedFile" | "UnsupportedFeature" | "MissingSelection" | "AmbiguousSelection"
    | "InvalidPayload" | "InvalidContinuation" | "InvalidReference";

export class NfxError extends Error {
    readonly code: ErrorCode;
    readonly scope: "module" | "input" | "file" | "image" | "graphic" | "des" | "text" | "sensrb";
    readonly segment: number | null;
    readonly attachment: number | null;
    readonly record: number | null;
    readonly field: string | null;
    readonly offset: number | null;
    readonly offsetKind: "file" | "payload" | null;
    constructor(code: ErrorCode, message: string);
}

export interface Segment {
    index: number;
    kind: "image" | "graphic" | "text" | "des" | "res";
    headerOffset: number;
    headerLength: number;
    dataOffset: number;
    dataLength: number;
}

export interface TreLocation {
    tag: string;
    /** Absolute first payload byte, immediately following the length field. */
    offset: number;
    length: number;
    area: "IXSHD" | "UDID" | "XHD" | "UDHD" | "SXSHD" | "TXSHD";
    /** One-based overflow DES number, null for inline data. */
    des: number | null;
}

export interface Attachment {
    attachment: number;
    records: TreLocation[];
}

export interface ImageInfo extends Segment {
    kind: "image";
    iid1: string;
    nrows: number;
    ncols: number;
    bands: number;
    pvtype: string;
    irep: string;
    abpp: number;
    nbpp: number;
    ic: string;
    tres: TreLocation[];
    sensrb: Attachment[];
}

export interface NitfInfo {
    version: "NITF02.10";
    headerLength: number;
    fileLength: number;
    ostaid: string;
    fdt: string;
    ftitle: string;
    /** All entries in file order. Indices count within each kind. */
    segments: Segment[];
    images: ImageInfo[];
    /** File-level TREs. Text metadata is indexed separately. */
    tres: TreLocation[];
    graphics: { index: number; tres: TreLocation[] }[];
    texts: { index: number; tres: TreLocation[] }[];
    bytesRead: number;
}

export interface SensrbResult {
    sensor: Sensrb;
    audit: SensorAudit;
}

export interface SensorAudit {
    schemaVersion: 1;
    offsetKind: "file" | "payload";
    segment: number | null;
    attachment: number | null;
    bytesRead: number;
    records: { record: number; offset: number; length: number }[];
    unknowns: UnknownFill[];
    groups: GroupLocation[];
    references: Reference[];
}

export interface UnknownFill {
    /** JSON Pointer relative to sensor. Array tokens are zero-based. */
    path: string;
    kind: "numeric" | "text";
    raw: string;
    record: number;
    offset: number;
}

/** Each fixed-stride physical run maps to consecutive logical samples. */
export interface GroupLocation {
    module: 11 | 12 | 13 | 15;
    physicalRecord: number;
    physicalGroup: number;
    logicalGroup: number;
    firstLogicalSample: number;
    count: number;
    /** First byte of the first sample and encoded bytes per sample. */
    offset: number;
    stride: number;
}

export interface Reference {
    uncertainty: number;
    side: "first" | "second";
    originalReference: string;
    resolvedReference: string;
    /** Byte offset of the reference token in the first record. */
    offset: number;
    physicalRecord: number;
    physicalGroup: number | null;
    physicalSample: number | null;
    logicalGroup: number | null;
    logicalSample: number | null;
}

export interface PointSet {
    point_set_type: string;
    p_row: number[];
    p_column: number[];
    p_latitude: number[];
    p_longitude: number[];
    p_elevation: number[];
    p_range: number[];
}

export interface Samples {
    numeric: number[];
    text: string[];
}

export interface TimeSeries {
    time_stamp_type: string;
    time_stamp_time: number[];
    time_stamp_value: Samples;
}

export interface PixelSeries {
    pixel_reference_type: string;
    pixel_reference_row: number[];
    pixel_reference_column: number[];
    pixel_reference_value: Samples;
}

export interface Uncertainty {
    uncertainty_first_type: string;
    uncertainty_second_type: string;
    uncertainty_value: number;
}

export interface Parameter {
    parameter_name: string;
    parameter_size: number;
    parameter_value: string[];
}

/** Scalar numbers use null for absence and NaN for an unknown fill. */
export interface Sensrb {
    cetag: "SENSRB";
    /** Only defined by a single physical instance. */
    cel: number | null;
    sensor: string;
    sensor_uri: string;
    platform: string;
    platform_uri: string;
    operation_domain: string;
    content_level: number;
    geodetic_system: string;
    geodetic_type: string;
    elevation_datum: string;
    length_unit: string;
    angular_unit: string;
    start_date: string;
    start_time: number;
    end_date: string;
    end_time: number;
    generation_count: number;
    generation_date: string;
    generation_time: string;
    detection: string;
    row_detectors: number | null;
    column_detectors: number | null;
    row_metric: number | null;
    column_metric: number | null;
    focal_length: number | null;
    row_fov: number | null;
    column_fov: number | null;
    calibrated: string;
    calibration_unit: string;
    principal_point_offset_x: number | null;
    principal_point_offset_y: number | null;
    radial_distort_1: number | null;
    radial_distort_2: number | null;
    radial_distort_3: number | null;
    radial_distort_limit: number | null;
    decent_distort_1: number | null;
    decent_distort_2: number | null;
    affinity_distort_1: number | null;
    affinity_distort_2: number | null;
    calibration_date: string;
    method: string;
    mode: string;
    row_count: number | null;
    column_count: number | null;
    row_set: number | null;
    column_set: number | null;
    row_rate: number | null;
    column_rate: number | null;
    first_pixel_row: number | null;
    first_pixel_column: number | null;
    reference_time: number;
    reference_row: number;
    reference_column: number;
    latitude_or_x: number;
    longitude_or_y: number;
    altitude_or_z: number;
    sensor_x_offset: number;
    sensor_y_offset: number;
    sensor_z_offset: number;
    sensor_angle_model: number | null;
    sensor_angle_1: number | null;
    sensor_angle_2: number | null;
    sensor_angle_3: number | null;
    platform_relative: string;
    platform_heading: number | null;
    platform_pitch: number | null;
    platform_roll: number | null;
    icx_north_or_x: number | null;
    icx_east_or_y: number | null;
    icx_down_or_z: number | null;
    icy_north_or_x: number | null;
    icy_east_or_y: number | null;
    icy_down_or_z: number | null;
    icz_north_or_x: number | null;
    icz_east_or_y: number | null;
    icz_down_or_z: number | null;
    attitude_q1: number | null;
    attitude_q2: number | null;
    attitude_q3: number | null;
    attitude_q4: number | null;
    velocity_north_or_x: number | null;
    velocity_east_or_y: number | null;
    velocity_down_or_z: number | null;
    transform_param: number[];
    point_data: PointSet[];
    time_stamped_data: TimeSeries[];
    pixel_referenced_data: PixelSeries[];
    uncertainty_data: Uncertainty[];
    additional_parameter_data: Parameter[];
}
