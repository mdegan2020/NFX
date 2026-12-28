import { mkdir, writeFile } from "node:fs/promises";
import { ascii, cases, multiple, overflowFile } from "./fixtures.js";
import { parity } from "./parity.js";
import { scanner } from "./scale.js";

const out = new URL("./data/", import.meta.url);
await mkdir(out, { recursive: true });
await writeFile(new URL("parity.json", out), JSON.stringify(parity.map(item => item.name)) + "\n");
for (const item of [...cases, ...parity]) {
    const payloads = item.payloads.map((_, index) => item.name + "-" + (index + 1) + ".bin");
    for (const [index, name] of payloads.entries()) {
        await writeFile(new URL(name, out), ascii(item.payloads[index]));
    }
    const fixture = { ...item, payloads };
    await writeFile(new URL(item.name + ".json", out), JSON.stringify(fixture, null, 2) + "\n");
}
await writeFile(new URL("multiple.ntf", out), ascii(multiple));
await writeFile(new URL("multiple.json", out), JSON.stringify({
    file: "multiple.ntf",
    images: [
        { segment: 1, attachments: ["minimal", "split"] },
        { segment: 2, attachments: ["complete"] },
    ],
}, null, 2) + "\n");
await writeFile(new URL("overflow.ntf", out), ascii(overflowFile));
await writeFile(new URL("overflow.json", out), JSON.stringify({
    file: "overflow.ntf",
    images: [
        { segment: 1, attachments: ["minimal", "split"] },
        { segment: 2, attachments: ["complete", "minimal"] },
    ],
}, null, 2) + "\n");
await writeFile(new URL("scanner.ntf", out), ascii(scanner().file));
console.log("Exported " + cases.length + " handoff and " + parity.length +
    " parity cases and three NITF files to " + out);
