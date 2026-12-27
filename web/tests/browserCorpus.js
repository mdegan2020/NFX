// Optional disk-backed worker checks. Use the final M11 suite and a
// trusted extracted kit. Compare cold reads with the checkout's ES build.
import assert from "node:assert/strict";
import { openAsBlob, readFileSync } from "node:fs";
import { basename, join } from "node:path";
import { fileURLToPath } from "node:url";
import { createNfxMetadata } from "../dist/index.js";
import { cases } from "./fixtures.js";

const suite = fileURLToPath(new URL("../../tests/data/m11/suite/", import.meta.url));

export async function checkBrowserCorpus(page, kit, worker) {
    const manifest = JSON.parse(readFileSync(join(suite, "manifest.json"), "utf8"));
    const files = manifest.files.filter(entry => entry.expect !== "reject").map(entry => join(suite, entry.file));
    const products = files.length;
    assert.equal(products, 27);
    for (const name of ["multiple", "overflow", "scanner"]) files.push(join(kit, "fixtures", name + ".ntf"));
    const wasmBytes = readFileSync(new URL("../dist/nfx.wasm", import.meta.url));
    const reader = await createNfxMetadata({ wasmBytes });

    // Pass filenames, never buffers, to exercise real File objects. A
    // separate picker leaves the inspector's change handler out of the test.
    const picker = await page.evaluateHandle(() => {
        const input = document.createElement("input");
        input.type = "file";
        input.multiple = true;
        return document.body.appendChild(input);
    });
    await picker.setInputFiles(files);
    const client = await page.evaluateHandle(source => {
        const url = URL.createObjectURL(new Blob([source], { type: "text/javascript" }));
        const thread = new Worker(url);
        const pending = new Map();
        let serial = 0;
        thread.onmessage = ({ data }) => {
            pending.get(data.id)?.(data);
            pending.delete(data.id);
        };
        return {
            ask: data => new Promise((resolve, reject) => {
                const id = ++serial;
                const timer = setTimeout(() => reject(new Error("Worker timeout " + id)), 30000);
                pending.set(id, result => { clearTimeout(timer); resolve(result); });
                thread.postMessage({ id, ...data });
            }),
            close() { thread.terminate(); URL.revokeObjectURL(url); },
        };
    }, worker);
    let images = 0, selections = 0, posts = 0;
    try {
        for (const [index, path] of files.entries()) {
            const { name, info, results } = await picker.evaluate(async (input, { client, index }) => {
                const file = input.files[index];
                const { value: info, error } = await client.ask({ file });
                if (error) throw new Error(JSON.stringify(error));
                const results = [];
                for (const im of info.images) {
                    for (const { attachment } of im.sensrb) {
                        const selection = { segment: im.index, attachment };
                        const { value, error } = await client.ask({ file, selection });
                        if (error) throw new Error(JSON.stringify(error));
                        const limited = await client.ask({ file,
                            selection: { ...selection, maxBytes: value.audit.bytesRead - 1 } });
                        results.push({ selection, value, code: limited.error?.code });
                    }
                }
                return { name: file.name, info, results };
            }, { client, index });
            assert.equal(name, basename(path));
            assert.deepEqual(info, await reader.inspectNitf(await openAsBlob(path)), name);
            if (index < products) images += info.images.length;
            for (const { selection, value, code } of results) {
                assert.equal(code, "ResourceLimit");
                assert.deepEqual(value, await reader.readSensrb(await openAsBlob(path), selection), name);
                for (const group of value.sensor.time_stamped_data) posts += group.time_stamp_time.length;
                selections++;
            }
        }
        assert.deepEqual({ images, selections, posts }, { images: 55, selections: 18, posts: 190014 });

        // Queue the detached cases together. Match replies by ID and
        // compare structured-cloned NaNs and error locations directly.
        const outputs = await client.evaluate(({ ask }, payloads) => Promise.all(payloads.map(parts =>
            ask({ records: parts.map(text => new TextEncoder().encode(text)) }))), cases.map(c => c.payloads));
        for (const [i, { value, error }] of outputs.entries()) {
            const fixture = cases[i];
            if (fixture.error) {
                for (const [key, field] of Object.entries(fixture.error)) assert.equal(error[key], field);
            } else assert.deepEqual(value, fixture.expected, fixture.name);
        }
        console.log(files.length, "disk files,", selections, "selections,", posts, "posts,", outputs.length, "detached cases");
    } finally {
        await client.evaluate(c => c.close());
        await client.dispose();
        await picker.evaluate(input => input.remove());
        await picker.dispose();
    }
}
