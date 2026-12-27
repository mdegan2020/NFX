// Exercise only the exported runtime files from an isolated consumer.
// Optional TSC_JS points at a local TypeScript bin/tsc for declaration checks.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { cp, mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { Worker } from "node:worker_threads";
import { once } from "node:events";
import { ascii, cases, overflowFile } from "./fixtures.js";

const folder = await mkdtemp(join(tmpdir(), "nfx-consumer-"));
const pkg = join(folder, "node_modules", "nfx-web");
const payload = cases.find(c => c.name === "split");

async function workerCheck(source, init) {
    const worker = new Worker(pathToFileURL(join(folder, "host.mjs")), {
        workerData: pathToFileURL(join(pkg, source)).href,
    });
    try {
        let id = 0;
        const ask = async message => {
            const response = once(worker, "message", { signal: AbortSignal.timeout(10000) });
            worker.postMessage({ id: ++id, ...message });
            const [reply] = await response;
            assert.equal(reply.id, id);
            return reply;
        };
        if (init) {
            assert.equal((await ask({})).error.code, "InvalidModule");
            assert.equal((await ask({ wasmBytes: new Uint8Array() })).error.code, "InvalidModule");
            await ask({ wasmBytes: await readFile(join(pkg, "nfx.wasm")) });
        }
        assert.equal((await ask({})).value.schemaVersion, 1);
        assert.equal((await ask({ wasmBytes: null })).error.code, "InvalidInput");
        assert.equal((await ask({})).value.schemaVersion, 1);
        const file = new Blob([overflowFile]);
        const selection = { segment: 1, attachment: 2 };
        const records = payload.payloads.map(ascii);
        const info = (await ask({ file })).value;
        assert.equal(info.images[0].sensrb[1].records[1].des, 2);
        assert.equal((await ask({ file, maxBytes: info.bytesRead - 1 })).error.code, "ResourceLimit");
        assert.deepEqual((await ask({ file, selection })).value.sensor, payload.expected.sensor);
        assert.deepEqual((await ask({ records })).value, payload.expected);
        assert.equal((await ask({ records, file })).error.code, "AmbiguousSelection");
        assert.equal((await ask({ records, maxBytes: 1 })).error.code, "ResourceLimit");
        assert.equal((await ask({ file, selection: { ...selection, maxBytes: 1 } })).error.code,
            "ResourceLimit");
        assert.equal((await ask({ file, selection: {} })).error.code, "MissingSelection");
        assert.equal((await ask({ file, selection, maxBytes: 2 })).error.code, "InvalidInput");
    } finally {
        await worker.terminate();
    }
}

try {
    await mkdir(pkg, { recursive: true });
    await cp(new URL("../dist/", import.meta.url), pkg, { recursive: true });
    const api = JSON.parse(await readFile(join(pkg, "package.json"), "utf8"));
    assert.equal(api.name, "nfx-web");
    assert.equal(api.exports["."].types, "./index.d.ts");
    assert.equal(api.exports["."].import, "./index.js");
    assert.equal(api.exports["./nfx.wasm"], "./nfx.wasm");
    await writeFile(join(folder, "package.json"), '{"type":"module"}');
    await writeFile(join(folder, "consumer.mjs"), `
        import { readFileSync } from "node:fs";
        import { createNfxMetadata } from "nfx-web";
        import assert from "node:assert/strict";
        globalThis.fetch = () => { throw new Error("offline"); };
        const wasmBytes = readFileSync(new URL(import.meta.resolve("nfx-web/nfx.wasm")));
        const reader = await createNfxMetadata({ wasmBytes });
        const info = await reader.inspectNitf(new Blob([readFileSync("overflow.ntf")]));
        assert.equal(info.images[1].sensrb.length, 2);
        // A wrapped global Blob can inherit its size property.
        globalThis.Blob = class extends Blob {};
        await import("nfx-web/nfx.js");
        const standalone = await globalThis.createNfxMetadata();
        assert.equal(standalone.version, reader.version);
        assert.deepEqual(await standalone.inspectNitf(new Blob([readFileSync("overflow.ntf")])), info);
    `);
    await writeFile(join(folder, "overflow.ntf"), overflowFile);
    const run = args => {
        const result = spawnSync(process.execPath, args, { cwd: folder, encoding: "utf8" });
        assert.equal(result.status, 0, result.stderr + result.stdout);
    };
    run(["consumer.mjs"]);
    if (process.env.TSC_JS) {
        const ts = await readFile(new URL("./consumer.ts", import.meta.url), "utf8");
        await writeFile(join(folder, "consumer.ts"), ts.replace('"../index.js"', '"nfx-web"'));
        await cp(new URL("./tsconfig.json", import.meta.url), join(folder, "tsconfig.json"));
        run([resolve(process.env.TSC_JS), "-p", "tsconfig.json"]);
    }
    await writeFile(join(folder, "host.mjs"), `
        import { workerData, parentPort } from "node:worker_threads";
        globalThis.self = globalThis;
        globalThis.fetch = () => { throw new Error("offline"); };
        globalThis.postMessage = value => parentPort.postMessage(value);
        await import(workerData);
        parentPort.on("message", data => self.onmessage({ data }));
    `);
    await workerCheck("examples/worker.js", true);
    await workerCheck("nfx.worker.js", false);
    console.log("Installed ES module, embedded scripts and both offline workers passed" +
        (process.env.TSC_JS ? " with consumer type checks." : "."));
} finally {
    await rm(folder, { recursive: true, force: true });
}
