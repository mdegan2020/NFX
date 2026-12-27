// Bundle this module and its imports in a worker. Supply WASM bytes in the
// first message. Values use structured cloning, which preserves NaN.
import { createNfxMetadata, NfxError } from "nfx-web";

const embeddedBytes = null;
let ready;
async function initialize(wasmBytes) {
    if (wasmBytes !== undefined) {
        if (embeddedBytes || ready)
            throw new NfxError("InvalidInput", "This worker already has a module");
        ready = createNfxMetadata({ wasmBytes });
    }
    if (!ready) {
        if (!embeddedBytes) throw new NfxError("InvalidModule", "Initialize with wasmBytes first");
        ready = createNfxMetadata({ wasmBytes: embeddedBytes });
    }
    const active = ready;
    try { return await active; }
    catch (error) {
        if (active === ready) ready = undefined;
        throw error;
    }
}

self.onmessage = async ({ data }) => {
    const id = data?.id;
    try {
        if (!data || typeof data !== "object" || Array.isArray(data))
            throw new NfxError("InvalidInput", "Supply a worker request");
        const { wasmBytes, file, selection, records, maxBytes } = data;
        const reader = await initialize(wasmBytes);
        let value;
        if (records !== undefined) {
            if (file !== undefined || selection !== undefined)
                throw new NfxError("AmbiguousSelection", "Choose file or detached records");
            value = reader.decodeSensrb(records, { maxBytes });
        } else if (selection !== undefined) {
            if (maxBytes !== undefined)
                throw new NfxError("InvalidInput", "Set selection.maxBytes for a file selection");
            value = await reader.readSensrb(file, selection);
        } else if (file !== undefined) {
            value = await reader.inspectNitf(file, { maxBytes });
        } else {
            value = { version: reader.version, schemaVersion: reader.schemaVersion };
        }
        self.postMessage({ id, value });
    } catch (error) {
        self.postMessage({ id, error: { ...error, message: error.message } });
    }
};
