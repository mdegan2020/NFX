// Launch only fresh, headless test profiles. No network server is involved.
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { readFileSync } from "node:fs";
import { ascii, cases, container, image, minimal, tre } from "./fixtures.js";

const { chromium, firefox } = createRequire(import.meta.url)("playwright");
const names = process.argv.slice(2);
const html = new URL("../dist/inspect.html", import.meta.url);
const worker = readFileSync(new URL("../dist/nfx.worker.js", import.meta.url), "utf8");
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
        assert.deepEqual(unexpected, []);
        console.log(name, browser.version(), "passed offline HTML and embedded worker");
    } finally {
        await browser.close();
    }
}
