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
const typedArrayName = Object.getOwnPropertyDescriptor(
    Object.getPrototypeOf(Uint8Array.prototype), Symbol.toStringTag).get;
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

function limit(options) {
    check(options !== null && typeof options === "object" && !Array.isArray(options),
        "Expected an options object");
    if (options.maxBytes === undefined) return Number.MAX_SAFE_INTEGER;
    const n = options.maxBytes;
    check(Number.isSafeInteger(n) && n >= 0, "maxBytes must be a nonnegative safe integer");
    return n;
}

function selection(options) {
    if (!options || options.segment == null || options.attachment == null) {
        throw new NfxError("MissingSelection", "Supply segment and attachment");
    }
    const { segment, attachment } = options;
    for (const index of [segment, attachment]) {
        if (Array.isArray(index)) throw new NfxError("AmbiguousSelection", "Select one occurrence");
        check(Number.isSafeInteger(index) && index > 0, "Selectors must be positive safe integers");
    }
    if (segment > 999) throw new NfxError("MissingSelection", "No such image", { segment, attachment });
    return { segment, attachment };
}

class Source {
    constructor(file, maxBytes, context) {
        check(file && typeof file.slice === "function" &&
            Number.isSafeInteger(file.size) && file.size >= 0, "Expected a Blob");
        this.file = file;
        this.size = file.size;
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
            bytes = new Uint8Array(await this.file.slice(offset, offset + length).arrayBuffer());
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
    check(Array.isArray(records) && records.length > 0, "Supply one nonempty list of payloads");
    const views = [];
    let total = 0;
    for (let i = 0; i < records.length; ++i) {
        const view = records[i];
        check(isBytes(view), "Each record must be a Uint8Array payload");
        const where = { scope: "sensrb", offsetKind: "payload", offset: 0, record: i + 1 };
        if (!view.length || view.length > 99985) {
            throw new NfxError("InvalidPayload", "Invalid SENSRB payload length", where);
        }
        total += view.length;
        if (total > maxBytes || total + 4 * records.length > 0xffffffff) {
            throw new NfxError("ResourceLimit", "Payload exceeds budget or WASM address space", where);
        }
        views.push(view);
    }
    const directory = 4 * views.length;
    const value = scratch(w, total + directory, ptr => {
        const sizes = new DataView(w.memory.buffer, ptr, directory);
        const data = new Uint8Array(w.memory.buffer, ptr + directory, total);
        let at = 0;
        for (const [index, bytes] of views.entries()) {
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

async function read(w, file, options) {
    const context = selection(options);
    const source = new Source(file, limit(options), context);
    const info = await scan(w, source);
    const image = info.images.find(entry => entry.index === context.segment);
    const sensor = image?.sensrb[context.attachment - 1];
    if (!sensor) throw new NfxError("MissingSelection", "No such SENSRB", { scope: "image", ...context });
    const payloads = [];
    for (const record of sensor.records) {
        payloads.push(await source.read(record.offset, record.length, payloads.length + 1));
    }
    try {
        return absolute(decode(w, payloads, source.max), sensor.records, source);
    } catch (error) {
        if (error instanceof NfxError && error.offsetKind === "payload") {
            Object.assign(error, context);
            error.offset += sensor.records[error.record - 1].offset;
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
    throw error;
}

export async function createNfxMetadata(options) {
    const wasmBytes = options?.wasmBytes;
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
    } catch {
        throw new NfxError("InvalidModule", "Expected an NFX metadata WASM module", { scope: "module" });
    }
    return Object.freeze({
        version,
        schemaVersion: 1,
        async inspectNitf(file, options = {}) {
            return scan(w, new Source(file, limit(options), {})).catch(diagnostic);
        },
        async readSensrb(file, options) {
            return read(w, file, options).catch(diagnostic);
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
