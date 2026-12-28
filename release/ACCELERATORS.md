# NFX · Optional Windows accelerators

Install the matching NFX MATLAB toolbox or source ZIP first. This ZIP
contains only the two win64 gateways and their documentation. It was
tested on Windows x64 and MATLAB R2026a Update 4. Both binaries use the
Microsoft Visual C++ x64 runtime. The OpenJPEG and libjpeg-turbo codec
libraries are linked statically. Keep the [notices](../THIRD_PARTY_NOTICES.md)
and [license](../LICENSE) with these binaries.

1. Extract the ZIP to its own versioned folder outside your MATLAB toolbox.
2. In MATLAB, choose Home, Set Path, Add Folder and add this folder's
   `src` alongside your existing MATLAB library. Preserve the nested
   `+nfx/+internal` directories. Avoid adding the entire directory tree.
3. Restart MATLAB if earlier binaries were loaded. Check both gateways.

```matlab
[v, builds] = nfx.version();
disp(v)
disp(builds.reader)
disp(builds.openjpeg)
assert(builds.reader.available && strcmp(builds.reader.version, v))
assert(builds.openjpeg.available && strcmp(builds.openjpeg.version, v))
```

The expected `info` values are `nfx-reader/5` and `2.5.4`.
If a check fails, verify the paths with `which nfx.internal.readerMex -all`
and `which nfx.internal.openjpegMex -all`. Remove previous copies.
Use `Backend="matlab"` for MATLAB decoding. See the [release notes](../RELEASE_NOTES.md)
for supported profiles and limits.

To remove acceleration, remove this extra `src` entry in Set Path,
restart MATLAB and verify both gateway flags are false. To upgrade,
replace this path with the matching new version. Keep the library's
own `src` entry in place. The file `release.json` identifies both
tested binaries and the source revision.
