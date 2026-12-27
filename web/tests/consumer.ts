// Compile a worker consumer without DOM or Node declarations.
import {
    createNfxMetadata, NfxError, type SensrbResult, type Sensrb,
} from "../index.js";

async function inspect(file: File, wasmBytes: Uint8Array) {
    const reader = await createNfxMetadata({ wasmBytes });
    const info = await reader.inspectNitf(file, { maxBytes: 50000 });
    const first = info.images[0]?.sensrb[0];
    if (!first) return;
    const records: Uint8Array[] = [];
    for (const record of first.records) {
        const bytes = file.slice(record.offset, record.offset + record.length);
        records.push(new Uint8Array(await bytes.arrayBuffer()));
    }
    const detached: SensrbResult = reader.decodeSensrb(records);
    const { sensor, audit } = await reader.readSensrb(file, {
        segment: 1, attachment: first.attachment, maxBytes: 1000000,
    });
    const fields: Sensrb = sensor;
    const posts: number[] | undefined = fields.time_stamped_data[0]?.time_stamp_time;
    const value: number | null = fields.velocity_north_or_x;
    const firstPath = audit.unknowns[0]?.path;
    const original = detached.audit.references[0]?.originalReference;

    // @ts-expect-error A segment alone leaves the logical occurrence unspecified.
    await reader.readSensrb(file, { segment: 1 });
    // @ts-expect-error A single byte array is not an ordered payload list.
    reader.decodeSensrb(wasmBytes);
    return { posts, value, firstPath, original };
}

declare const file: File;
declare const wasm: Uint8Array;
inspect(file, wasm).catch((error: unknown) => {
    if (error instanceof NfxError) console.error(error.code, error.offset);
});
