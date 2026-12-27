// Build from the checkout. Runtime code and examples have no JS dependencies.
import { spawnSync } from "node:child_process";
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(fileURLToPath(import.meta.url));
const read = name => readFileSync(join(root, name), "utf8");
const pkg = JSON.parse(read("package.json"));
if (!/^\d+\.\d+\.\d+(?:-[\w.-]+)?$/.test(pkg.version)) throw new Error("Invalid package version");
const dist = join(root, "dist");
mkdirSync(dist, { recursive: true });
const binary = join(dist, "nfx.wasm");
const { WASI_SDK_PATH } = process.env;
if (!WASI_SDK_PATH) throw new Error("Set WASI_SDK_PATH to the WASI SDK installation");
const compiler = join(resolve(WASI_SDK_PATH), "bin", process.platform === "win32" ? "clang++.exe" : "clang++");
const native = "../native/metadata/";
const flags = [
    '-DNFX_WEB_VERSION="' + pkg.version + '"',
    "-std=c++17", "-Oz", "-flto", "-fno-exceptions", "-fno-rtti", "-mexec-model=reactor",
    "-Wall", "-Wextra", "-Wpedantic", "-Werror", "-Wl,--strip-all",
    ...["fd_write", "fd_seek", "fd_close", "random_get"].map(f => "-Wl,--wrap=__wasi_" + f),
    "-I" + native + "include", "-I" + native + "src",
    native + "src/common.cpp", native + "src/index.cpp", native + "src/sensor.cpp",
    "src/bridge.cpp", "src/standalone.cpp", "-o", binary,
];
const build = spawnSync(compiler, flags, { cwd: root, stdio: "inherit" });
if (build.error) throw build.error;
if (build.status !== 0) process.exit(1);
const wasm = readFileSync(binary);
const module = new WebAssembly.Module(wasm);
if (WebAssembly.Module.imports(module).length) throw new Error("Offline WASM must have no imports");

const source = read("src/index.js").replace("__PACKAGE_VERSION__", pkg.version);
writeFileSync(join(dist, "index.js"), source);
const library = source.replace(/^export /gm, "");
const embedded = "(() => {\n" + library + "\n"
    + "const bytes = Uint8Array.from(atob('" + wasm.toString("base64") + "'), c => c.charCodeAt(0));\n"
    + "globalThis.NfxError = NfxError;\n"
    + "globalThis.createNfxMetadata = () => createNfxMetadata({ wasmBytes: bytes });\n})();\n";
writeFileSync(join(dist, "nfx.js"), embedded);
const worker = read("examples/worker.js").replace('import { createNfxMetadata, NfxError } from "nfx-web";',
    () => library)
    .replace("const embeddedBytes = null;", "const embeddedBytes = Uint8Array.from(atob('"
        + wasm.toString("base64") + "'), c => c.charCodeAt(0));");
if (/^import /m.test(worker) || !worker.includes("const embeddedBytes = Uint8Array.from"))
    throw new Error("Worker did not embed the package");
writeFileSync(join(dist, "nfx.worker.js"), worker);
const html = read("examples/inspect.html").replace("/* NFX_BUNDLE */", () => embedded);
writeFileSync(join(dist, "inspect.html"), html);
for (const file of ["index.d.ts", "CONTRACT.md", "NOTICES.txt", "../LICENSE"]) {
    copyFileSync(join(root, file), join(dist, file.split("/").pop()));
}
writeFileSync(join(dist, "README.md"), read("USAGE.md").replace("(../LICENSE)", "(LICENSE)"));
mkdirSync(join(dist, "examples"), { recursive: true });
copyFileSync(join(root, "examples/worker.js"), join(dist, "examples/worker.js"));
const { scripts, devDependencies, ...metadata } = pkg;
writeFileSync(join(dist, "package.json"), JSON.stringify({
    ...metadata,
    exports: {
        ".": { types: "./index.d.ts", import: "./index.js" },
        "./nfx.wasm": "./nfx.wasm",
        "./nfx.js": "./nfx.js",
        "./nfx.worker.js": "./nfx.worker.js",
    },
}, null, 2) + "\n");
console.log("nfx-web", pkg.version, wasm.length, "WASM bytes, zero imports");
