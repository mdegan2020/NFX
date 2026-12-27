// Bundle this module and its imports in a worker. Supply WASM bytes in the
// first message. Values use structured cloning, which preserves NaN.
import { createNfxMetadata } from "nfx-web";

let ready;
self.onmessage = async ({ data }) => {
    const { id, wasmBytes, file, selection, records } = data;
    try {
        if (wasmBytes) ready = createNfxMetadata({ wasmBytes });
        if (!ready) throw new Error("Initialize with wasmBytes first");
        const reader = await ready;
        let value;
        if (records) value = reader.decodeSensrb(records);
        else if (selection) value = await reader.readSensrb(file, selection);
        else if (file) value = await reader.inspectNitf(file);
        else value = { version: reader.version, schemaVersion: reader.schemaVersion };
        self.postMessage({ id, value });
    } catch (error) {
        self.postMessage({ id, error: { ...error, message: error.message } });
    }
};
