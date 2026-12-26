# Independent reader checks

The ordinary suite includes a literal NITF and negative controls. External
files and performance runs are opt-in. Keep imagery, manifests, timings and
reports under ignored `tests/data`, `tests/output` or `artifacts`. The test
helpers use MATLAB's JVM for SHA-256.

## Generate a reference set

From the project root in PowerShell, choose a new destination folder.
Only this generator uses Python and [jbpy](https://github.com/ValkyrieSystems/jbpy).
The generator has no NFX dependency.

```powershell
python -m pip install --target artifacts/interop-python jbpy==0.7.0
$env:PYTHONPATH = 'artifacts/interop-python'
python tests/interop/generate.py tests/data/reference --encoder $env:NFX_OPENJPEG
```

Omit all encoder options for NC only. Use `--cjpeg` with the path to
libjpeg-turbo 3.2.2 cjpeg to add a C5 file containing 8-, 10-, 12-, 14-
and 16-bit MONO and 8-bit RGB imagery. Python constructs NITF APP6 and
assembles independently compressed blocks with seven predictors and restarts.
The same option creates a second file with M5 12- and 16-bit monochrome
and 8-bit RGB segments. jbpy writes the block and pad masks. Each image
omits the first and last block and includes pad pixels in stored blocks.
To add JPEG2000, use `--encoder` with the
path to OpenJPEG 2.5.4 `opj_compress`. The generator creates a three-image
file with 16-bit monochrome, RGB and an image smaller than one block.
The optional file has lossless NPJE and EPJE images. The CLI encodes the
wavelet data. Python constructs the capability declaration and tile length
tables, jbpy writes the container and J2KLRA, and independent source
samples provide the expected values. The CLI and the legacy MEX share a
codec family. MATLAB provides another decode path.

```matlab
manifest = fullfile('tests', 'data', 'reference', 'manifest.json');
results = runTests(Corpus=manifest);
% Also require the optional in-memory OpenJPEG binary.
results = runTests(Corpus=manifest, OpenJPEGMex=true, NativeReader=true);
```

## Supply other local files

Use JSON version 1. Name the independent producer and supply one entry per
file and one reference per image in file order. This abbreviated example
shows the fields. Replace each digest with 64 lowercase hexadecimal digits.

```json
{
  "version": 1, "producer": "source or reference reader",
  "files": [{
    "file": "example.ntf", "sha256": "...", "ostaid": "ORIGIN",
    "texts": 0, "des": 0,
    "images": [{
      "iid1": "EXAMPLE", "ic": "NC", "profile": "NC",
      "rows": 32, "columns": 64, "bands": 1, "frames": 1,
      "abpp": 12, "nbpp": 16, "pixelClass": "uint16",
      "pixels": "...", "stored": "..."
    }]
  }]
}
```

- Place files next to the manifest. Use supported, standalone files
  expected to survive byte-identical rewrites. Include overflow in `des`.
- `sha256` covers the entire original file. `stored` covers the exact
  image data field of length LI, including any edge padding or masks.
- `pixels` covers significant image samples with native bit justification
  and no storage padding. Vary row fastest, then column, band and frame.
  Serialize uint16 values low byte first. Use known source arrays or
  independent reference decodes to produce these hashes.
- Optional `padMask` covers a logical image in column-major order, one
  byte per pixel (1 for omitted or padded, 0 otherwise). For mixed files
  use an empty string on other images to keep a common record structure.
- Use `NC`, `C5`, `M5`, `NPJE` or `EPJE` for `profile`. The tests compare metadata-only,
  deferred selected and full reads, original compressed snapshots, native
  classes, dimensions, every sample through its digest and rewritten bytes.
  Each deferred image also supplies a bottom-right chip across all bands
  and frames. The expected values come from the digest-checked full image.
  No data is uploaded. Test output files use a temporary folder.

## Benchmark a workload

```matlab
report = runReaderBenchmarks();
[report, measurements] = runReaderBenchmarks(Profile="NPJE", ...
    Shape=[1536 4608], Segments=5, Backends=["matlab" "mex" "native"], ...
    Threads=[4 8], Samples=5);
report = runReaderBenchmarks(Corpus=manifest, FileIndex=2, Samples=10);
```

Use `Profile="EPJE"` for the other progression and `Shape=[5000 15000]`
for full resolution. Set `OpenJPEG` to an encoder path to generate C8
fixtures on a machine without MEX. By default a synthetic workload uses
the local MEX encoder when `NFX_OPENJPEG` is unset. NC needs no encoder.
The deterministic synthetic workload uses 16-bit samples. The manifest
form uses the supplied file directly and ignores the generation options.

- Each job uses one first call, one warmup, then a fixed number of
  `matlab.perftest` samples with one checked read per sample. Time includes
  file access, headers, decoding and object restoration. Generation and
  verification are outside the timer.
  `First_s` and `FirstCPU_s` reflect the first call for that job in this
  process. OS caches may already be warm. No cache flush is performed.
- Compare the same digest, machine, MATLAB release, decoder and thread
  settings. Use the raw `measurements` for sample details. Median and
  nearest-rank p95 are in seconds. Use at least 20 samples for tails.
  Repeat noisy comparisons, especially when `CV` exceeds 0.1.
- Throughputs use decimal megasamples and MB for selected image data only.
  `Backend` records the request. `EffectiveBackend` identifies the resolved
  decoder. Use `"native"` for all native codecs, or `"mex"` to request
  only the original OpenJPEG MEX and use MATLAB for other formats.
  With both binaries installed, the `"native"` jobs use the C++ reader
  and its shared codec thread budget. With only the original MEX, C8 jobs
  resolve to `"mex"`. Check `EffectiveBackend` before comparing results.
  For JPEG2000, rebuild both binaries with the same optimized OpenJPEG
  library first. Compare one segment and the full selection at several
  thread counts. Short jobs can favor the original MEX, while concurrent
  tile reads can save more time on larger single-band collections.
  `Profile` describes the selected images or the file for metadata-only
  reads. `Rows` and `Columns` describe the first image. `Threads` is a request.
  MATLAB jobs run once per selection with no native thread setting applied.
  `Staged_MB` estimates C8 bytes written to temporary decoder inputs.
  `ProcessPeak_MiB` is the Windows process lifetime high-water mark after
  the first call, including setup and prior jobs. It is NaN off Windows.
  Use a fresh process for a memory comparison.
- Timings do not impose functional pass thresholds. Save reports locally
  with `writetable(report, fullfile('artifacts','reader.csv'))` after
  creating the directory if needed.
