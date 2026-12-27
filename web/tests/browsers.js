// Launch only fresh, headless test profiles. No network server is involved.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { ascii, cases, container, image, minimal, overflowFile, tre } from "./fixtures.js";
import { scanner } from "./scale.js";

const { file: longFile, records: physical } = scanner();
const { chromium, firefox } = createRequire(import.meta.url)("playwright");
const names = process.argv.slice(2);
let kit;
if (names[0] === "--m11") {
    names.shift();
    assert.ok(names.length, "Supply the path to an extracted NFX Web kit");
    kit = resolve(names.shift());
}
const asset = name => kit ? pathToFileURL(join(kit, "package", name))
    : new URL("../dist/" + name, import.meta.url);
const html = asset("inspect.html");
const worker = readFileSync(asset("nfx.worker.js"), "utf8");
const moduleSource = readFileSync(asset("index.js"), "utf8");
const moduleWorker = readFileSync(asset("examples/worker.js"), "utf8");
const wasm = readFileSync(asset("nfx.wasm")).toString("base64");
const example = container([[image(tre(minimal)), "X"]]);
const engines = { chrome: [chromium, "chrome"], edge: [chromium, "msedge"], firefox: [firefox] };

for (const name of names.length ? names : Object.keys(engines)) {
    const [engine, channel] = engines[name];
    const browser = await engine.launch({ headless: true, channel });
    try {
        const context = await browser.newContext({ offline: true, serviceWorkers: "block" });
        const unexpected = [];
        context.on("request", r => {
            if (/^https?:/.test(r.url())) unexpected.push(r.url());
        });
        const page = await context.newPage();
        page.on("pageerror", error => unexpected.push(error.message));
        await page.goto(html.href);
        await page.waitForFunction(() => document.querySelector("#status").textContent.startsWith("Ready"));
        await page.locator("#file").setInputFiles({
            name: "sample.ntf", mimeType: "application/octet-stream", buffer: Buffer.from(ascii(example)),
        });
        await page.locator("button").click();
        await page.waitForFunction(() => document.querySelector("#status").textContent.includes("TEST SENSOR"));
        const sensor = JSON.parse(await page.locator("#output").textContent()).sensor;
        assert.equal(sensor.latitude_or_x, 40);
        assert.equal(sensor.reference_column, "unknown");
        const value = await page.evaluate(async ({ worker, example }) => {
            const url = URL.createObjectURL(new Blob([worker], { type: "text/javascript" }));
            const thread = new Worker(url);
            try {
                return await new Promise((resolve, reject) => {
                    const timer = setTimeout(() => reject(new Error("Worker timeout")), 10000);
                    thread.onmessage = ({ data }) => { clearTimeout(timer); resolve(data); };
                    thread.onerror = e => reject(new Error(e.message));
                    thread.postMessage({ id: 7, file: new File([example], "test.ntf"),
                        selection: { segment: 1, attachment: 1 } });
                });
            } finally {
                thread.terminate();
                URL.revokeObjectURL(url);
            }
        }, { worker, example });
        assert.equal(value.id, 7);
        assert.deepEqual(value.value?.sensor, cases[0].expected.sensor, JSON.stringify(value.error));
        await page.locator("#file").setInputFiles({
            name: "overflow.ntf", mimeType: "application/octet-stream", buffer: Buffer.from(ascii(overflowFile)),
        });
        await page.waitForFunction(() => document.querySelectorAll("#target option").length === 4);
        await page.locator("#target").selectOption("1/2");
        await page.locator("button").click();
        await page.waitForFunction(() => document.querySelector("#status").textContent.includes("TEST SENSOR"));
        const split = JSON.parse(await page.locator("#output").textContent());
        assert.deepEqual(split.sensor.time_stamped_data[0].time_stamp_time, [1, 2, 2, 1]);
        assert.equal(split.audit.bytesRead, cases.find(c => c.name === "split").expected.audit.bytesRead);
        if (kit) {
            const { checkBrowserCorpus } = await import("./browserCorpus.js");
            await checkBrowserCorpus(page, kit, worker);
        }
        // A file: origin can reject even a single-line module worker.
        // Supply a page origin from memory. All other requests remain
        // blocked, including any attempted WASM or module fetch.
        const origin = "https://nfx.invalid/";
        await context.route("**/*", route => route.request().url() === origin
            ? route.fulfill({ contentType: "text/html", body: "<!doctype html>" }) : route.abort());
        // Firefox checks the offline flag before consulting the route.
        // Allow only the locally fulfilled navigation, then go offline.
        await context.setOffline(false);
        await page.goto(origin);
        await context.setOffline(true);
        const roundTrip = await page.evaluate(async ({ moduleSource, moduleWorker, wasm, overflowFile }) => {
            const url = text => URL.createObjectURL(new Blob([text], { type: "text/javascript" }));
            // Bundle into a single module worker to avoid secondary loads
            // from the opaque origin of a locally opened file.
            const workerUrl = url(moduleWorker.replace(/^import .*;$/m, () => moduleSource));
            const thread = new Worker(workerUrl, { type: "module" });
            const ask = data => new Promise((resolve, reject) => {
                const timer = setTimeout(() => reject(new Error("Worker timeout")), 10000);
                thread.onmessage = ({ data }) => { clearTimeout(timer); resolve(data); };
                thread.onerror = event => reject(new Error(event.message));
                thread.postMessage(data);
            });
            try {
                const wasmBytes = Uint8Array.from(atob(wasm), c => c.charCodeAt(0));
                const file = new File([overflowFile], "overflow.ntf");
                const init = await ask({ id: 1, wasmBytes });
                const selection = { segment: 2, attachment: 1 };
                const read = await ask({ id: 2, file, selection });
                const limit = await ask({ id: 3, file, maxBytes: 1 });
                return { init, read, limit };
            } finally {
                thread.terminate();
                URL.revokeObjectURL(workerUrl);
            }
        }, { moduleSource, moduleWorker, wasm, overflowFile });
        assert.equal(roundTrip.init.value?.schemaVersion, 1, JSON.stringify(roundTrip.init.error));
        assert.deepEqual(roundTrip.read.value?.sensor, cases.find(c => c.name === "complete").expected.sensor);
        assert.equal(roundTrip.limit.error.code, "ResourceLimit");
        const scaled = await page.evaluate(async ({ worker, longFile, first, last }) => {
            const url = URL.createObjectURL(new Blob([worker], { type: "text/javascript" }));
            const thread = new Worker(url);
            const ask = data => new Promise((resolve, reject) => {
                const timer = setTimeout(() => reject(new Error("Worker timeout")), 15000);
                thread.onmessage = ({ data }) => { clearTimeout(timer); resolve(data); };
                thread.onerror = e => reject(new Error(e.message));
                thread.postMessage(data);
            });
            try {
                const file = new File([longFile], "scanner.ntf");
                const info = await ask({ id: 4, file });
                const selected = await ask({ id: 5, file, selection: { segment: 1, attachment: 1 } });
                const records = [first, last].map(s => new TextEncoder().encode(s));
                const orphan = await ask({ id: 6, records: records.slice(1) });
                const recovered = await ask({ id: 7, records });
                const { sensor, audit } = selected.value;
                return {
                    bytes: info.value.bytesRead, records: audit.records.length,
                    lengths: sensor.time_stamped_data.map(g => g.time_stamp_time.length),
                    last: sensor.time_stamped_data.at(-1).time_stamp_value.numeric.at(-1),
                    error: orphan.error.code, recovered: recovered.value.audit.records.length,
                    fill: Number.isNaN(sensor.reference_row),
                };
            } finally {
                thread.terminate();
                URL.revokeObjectURL(url);
            }
        }, { worker, longFile, first: physical[0], last: physical.at(-1) });
        assert.deepEqual(scaled, {
            bytes: 1228, records: 12, lengths: Array(6).fill(5000), last: (4999 + 5) % 70,
            error: "InvalidContinuation", recovered: 2, fill: true,
        });
        assert.deepEqual(unexpected, [origin]);
        console.log(name, browser.version(), "passed offline HTML, overflow, embedded and ES workers, 30,000 posts");
    } finally {
        await browser.close();
    }
}
