// The build substitutes the package version. There are no runtime imports.
const version = "__PACKAGE_VERSION__";
const decodeText = new TextDecoder("utf-8", { fatal: true });

export class NfxError extends Error {
    constructor(code, message, context = {}) {
        super(message);
        this.name = "NfxError";
        this.code = code;
        for (const key of ["scope", "offset", "field", "segment", "attachment", "record", "offsetKind"]) {
            this[key] = context[key] ?? null;
        }
        this.scope ??= "input";
    }
}

// Use built-in brands so views from another realm work too. A mismatched
// element type could otherwise make the byte directory disagree with memory.
const typedProperty = key => Object.getOwnPropertyDescriptor(
    Object.getPrototypeOf(Uint8Array.prototype), key).get;
const typedArrayName = typedProperty(Symbol.toStringTag);
const byteLength = typedProperty("byteLength");
const byteOffset = typedProperty("byteOffset");
const bufferOf = typedProperty("buffer");
const isBytes = view => ArrayBuffer.isView(view) && typedArrayName.call(view) === "Uint8Array";
function isBuffer(value) {
    if (value == null) return false;
    try {
        Object.getOwnPropertyDescriptor(ArrayBuffer.prototype, "byteLength").get.call(value);
        return true;
    } catch { return false; }
}

function check(ok, message) {
    if (!ok) throw new NfxError("InvalidInput", message);
}

// Keep property access on supplied objects inside a diagnostic boundary.
function argument(access) {
    try { return access(); }
    catch { throw new NfxError("InvalidInput", "Cannot access the supplied argument"); }
}

function limit(options) {
    check(options !== null && typeof options === "object" && !Array.isArray(options),
        "Expected an options object");
    const n = argument(() => options.maxBytes);
    if (n === undefined) return Number.MAX_SAFE_INTEGER;
    check(Number.isSafeInteger(n) && n >= 0, "maxBytes must be a nonnegative safe integer");
    return n;
}

function selection(options) {
    if (Array.isArray(options)) throw new NfxError("AmbiguousSelection", "Select one occurrence");
    const [segment, attachment] = argument(() => [options?.segment, options?.attachment]);
    if (segment == null || attachment == null) {
        throw new NfxError("MissingSelection", "Supply segment and attachment");
    }
    for (const index of [segment, attachment]) {
        if (Array.isArray(index)) throw new NfxError("AmbiguousSelection", "Select one occurrence");
        check(Number.isSafeInteger(index) && index > 0, "Selectors must be positive safe integers");
    }
    if (segment > 999) throw new NfxError("MissingSelection", "No such image", { segment, attachment });
    return { segment, attachment };
}

// Cache private locations for immutable native files only. A custom
// range provider or Blob subclass may return different bytes on a later
// call. Never retain any public inspection result or sensor payload.
const nativeBlob = globalThis.Blob?.prototype;
const nativeSlice = nativeBlob?.slice;
const nativeSize = nativeBlob && Object.getOwnPropertyDescriptor(nativeBlob, "size")?.get;
function immutable(file) {
    if (!nativeSize || file.slice !== nativeSlice || Object.hasOwn(file, "size")) return false;
    const proto = Object.getPrototypeOf(file);
    if (proto !== nativeBlob && proto !== globalThis.File?.prototype) return false;
    try { return file.size === nativeSize.call(file); }
    catch { return false; }
}

class Source {
    constructor(file, maxBytes, context) {
        try {
            this.file = file;
            this.size = file?.size;
            this.slice = file?.slice;
            this.native = file != null && immutable(file);
        } catch {
            throw new NfxError("IOError", "Cannot access file metadata", { scope: "file", ...context });
        }
        check(typeof this.slice === "function" &&
            Number.isSafeInteger(this.size) && this.size >= 0, "Expected a Blob");
        this.max = maxBytes;
        this.context = context;
        this.used = 0;
    }

    async read(offset, length, record) {
        const context = { scope: record ? "sensrb" : "file", offsetKind: "file",
            ...this.context, offset, record };
        if (!Number.isSafeInteger(offset) || offset < 0 || length > this.size - offset) {
            throw new NfxError("MalformedFile", "Range outside file", context);
        }
        if (length > this.max - this.used) {
            throw new NfxError("ResourceLimit", "Read exceeds maxBytes", context);
        }
        this.used += length;
        let bytes;
        try {
            const slice = this.native ? nativeSlice : this.slice;
            const chunk = slice.call(this.file, offset, offset + length);
            const buffer = await chunk.arrayBuffer();
            if (!isBuffer(buffer)) throw new TypeError();
            bytes = new Uint8Array(buffer);
        } catch {
            throw new NfxError("IOError", "Cannot read file range", context);
        }
        if (bytes.length !== length) {
            context.offset += Math.min(length, bytes.length);
            throw new NfxError("IOError", "Short or oversized file range", context);
        }
        return bytes;
    }
}

function result(w, ok, context) {
    const text = decodeText.decode(new Uint8Array(w.memory.buffer, w.outPtr() >>> 0, w.outSize() >>> 0));
    const value = JSON.parse(text);
    if (ok) return value;
    throw new NfxError(value.code, value.message, {
        ...context, ...value, segment: value.segment ?? context.segment,
    });
}

function scratch(w, n, use) {
    const ptr = w.reserve(n) >>> 0;
    if (!ptr) throw new NfxError("ResourceLimit", "WASM allocation failed");
    try {
        return use(ptr);
    } finally {
        w.release(ptr);
    }
}

async function scan(w, source) {
    const handle = w.start(source.size, source.context.segment ?? 0);
    try {
        for (let n = w.length(handle); n; n = w.length(handle)) {
            const bytes = await source.read(w.offset(handle), n);
            scratch(w, n, ptr => {
                new Uint8Array(w.memory.buffer, ptr, n).set(bytes);
                w.feed(handle, ptr, n);
            });
        }
        return result(w, w.finish(handle), { ...source.context, offsetKind: "file" });
    } finally {
        w.dispose(handle);
    }
}

function decode(w, records, maxBytes) {
    check(Array.isArray(records), "Supply one nonempty list of payloads");
    const count = argument(() => records.length);
    check(Number.isSafeInteger(count) && count > 0, "Supply one nonempty list of payloads");
    const views = [];
    let total = 0;
    for (let i = 0; i < count; ++i) {
        const view = argument(() => records[i]);
        check(isBytes(view), "Each record must be a Uint8Array payload");
        const where = { scope: "sensrb", offsetKind: "payload", offset: 0, record: i + 1 };
        const n = byteLength.call(view);
        if (!n) throw new NfxError("InvalidPayload", "Truncated field", { ...where, field: "general_data" });
        if (n > 99985) throw new NfxError("InvalidPayload", "Payload too large", { ...where, field: "cel" });
        total += n;
        if (total > maxBytes || total + 4 * count > 0xffffffff) {
            throw new NfxError("ResourceLimit", "Payload exceeds budget or WASM address space", where);
        }
        // A caller may shadow .length or resize a buffer while a later
        // array element is evaluated. Lock the intended byte extent.
        views.push(new Uint8Array(bufferOf.call(view), byteOffset.call(view), n));
    }
    const directory = 4 * views.length;
    const value = scratch(w, total + directory, ptr => {
        const sizes = new DataView(w.memory.buffer, ptr, directory);
        const data = new Uint8Array(w.memory.buffer, ptr + directory, total);
        let at = 0;
        for (const [index, bytes] of views.entries()) {
            check(bytes.length > 0, "Payload detached or resized during decoding");
            sizes.setUint32(4 * index, bytes.length, true);
            data.set(bytes, at);
            at += bytes.length;
        }
        return result(w, w.decode(ptr, views.length), { offsetKind: "payload" });
    });
    for (const fill of value.audit.unknowns) {
        if (fill.kind !== "numeric") continue;
        const path = fill.path.slice(1).split("/");
        const key = path.pop();
        const obj = path.reduce((parent, field) => parent[field], value.sensor);
        obj[key] = NaN;
    }
    return value;
}

function absolute(result, locations, source) {
    const { audit } = result;
    const base = i => locations[i - 1].offset;
    audit.offsetKind = "file";
    audit.bytesRead = source.used;
    Object.assign(audit, source.context);
    for (const record of audit.records) record.offset = base(record.record);
    for (const fill of audit.unknowns) fill.offset += base(fill.record);
    for (const group of audit.groups) group.offset += base(group.physicalRecord);
    for (const ref of audit.references) ref.offset += base(1);
    return result;
}

async function inspect(w, file, options, cache) {
    const source = new Source(file, limit(options), {});
    const info = await scan(w, source);
    if (source.native) {
        cache.set(file, info.images.map(image => image.sensrb.map(sensor =>
            sensor.records.map(({ offset, length }) => ({ offset, length })))));
    }
    return info;
}

async function read(w, file, options, cache) {
    const context = selection(options);
    const source = new Source(file, limit(options), context);
    const prior = source.native && cache.get(file);
    let records;
    if (prior) {
        records = prior[context.segment - 1]?.[context.attachment - 1];
    } else {
        const info = await scan(w, source);
        const image = info.images.find(entry => entry.index === context.segment);
        records = image?.sensrb[context.attachment - 1]?.records;
    }
    if (!records) throw new NfxError("MissingSelection", "No such SENSRB", { scope: "image", ...context });
    const payloads = [];
    for (const record of records) {
        payloads.push(await source.read(record.offset, record.length, payloads.length + 1));
    }
    try {
        return absolute(decode(w, payloads, source.max), records, source);
    } catch (error) {
        if (error instanceof NfxError && error.offsetKind === "payload") {
            Object.assign(error, context);
            error.offset += records[error.record - 1].offset;
            error.offsetKind = "file";
        }
        throw error;
    }
}

function diagnostic(error) {
    if (error instanceof NfxError) throw error;
    if (error instanceof WebAssembly.RuntimeError || error instanceof RangeError) {
        throw new NfxError("ResourceLimit", "Metadata processing exceeded runtime capacity");
    }
    throw new NfxError("InvalidInput", "Unable to process the supplied input");
}

export async function createNfxMetadata(options) {
    const wasmBytes = argument(() => options?.wasmBytes);
    check(isBytes(wasmBytes) || isBuffer(wasmBytes),
        "Supply the WASM module bytes");
    let w;
    try {
        const { instance } = await WebAssembly.instantiate(wasmBytes, {});
        w = instance.exports;
        if (!(w.memory instanceof WebAssembly.Memory) || w.schema() !== 1 ||
            !["_initialize", "reserve", "release", "outPtr", "outSize", "decode", "start",
              "offset", "length", "feed", "finish", "dispose"].every(k => typeof w[k] === "function")) {
            throw new Error();
        }
        w._initialize();
        const stamp = new Uint8Array(w.memory.buffer, w.packageVersion() >>> 0, version.length + 1);
        if (decodeText.decode(stamp) !== version + "\0") throw new Error();
    } catch {
        throw new NfxError("InvalidModule", "Expected the matching NFX Web " + version + " WASM module", { scope: "module" });
    }
    const cache = new WeakMap();
    return Object.freeze({
        version,
        schemaVersion: 1,
        async inspectNitf(file, options = {}) {
            return inspect(w, file, options, cache).catch(diagnostic);
        },
        async readSensrb(file, options) {
            return read(w, file, options, cache).catch(diagnostic);
        },
        decodeSensrb(records, options = {}) {
            try {
                return decode(w, records, limit(options));
            } catch (error) {
                return diagnostic(error);
            }
        },
    });
}
