# NFX · NITF File eXchange

Use **one** MATLAB library installation. NFX works from source on its
own. Both distributions include the same MATLAB library, examples,
completion metadata and seven PDF manuals. See [release notes](../RELEASE_NOTES.md)
for tested platforms, support boundaries and the Add-On Manager version.

## Start with the toolbox

Open the `.mltbx` file in MATLAB and choose Install. MATLAB adds only
the installed `src` folder. Open the Getting Started guide and click
Run. To find this folder later, open the NFX entry in Add-On Manager.
The example is `examples/nfxGettingStarted.m`. It creates a temporary
image, reads a region, loads all 24 samples and removes the temporary file.

To update, close any sessions using the previous version and install the
new toolbox with replacement enabled. To remove it, use Add-On Manager.
Keep your own data outside the installation directory.

## Start with the source ZIP

Extract to a new directory. In MATLAB, select Home, Set Path, Add Folder.
Select only `src`, the parent of `+nfx`. Save the path if desired.
Open `examples/nfxGettingStarted.m` in the Editor and choose Run. If
prompted, change the current folder to `examples` for this demo.
The example requires no input files.

To update, extract to a separate directory, remove the old `src` path
and add the new one. To uninstall, remove the path. Restart MATLAB
before deleting any previous installation or replacing loaded binaries.

## Confirm the installation

```matlab
which nfx.File -all
[v, gateways] = nfx.version();
disp(v)
disp(gateways.reader)
disp(gateways.openjpeg)
```

Expect a single `nfx.File` definition. Both gateways are optional.
The [Windows accelerator ZIP](../RELEASE_NOTES.md#windows-accelerators)
has a separate `src` folder. You can also build the gateways from the
source distribution using `buildNativeReader` and `buildOpenJPEGMex`.
Choose one source for the binaries and match the NFX version.

## Read a file

```matlab
[file, ok, status] = nfx.File.read("capture.ntf");
if ~ok
    disp(status)
    return
end
disp(file.header)
if ~isempty(file.images)
    disp(file.images(1).header)
end
```

Pixels are deferred by default. Keep the input file available. Use
`[file, ok, status] = file.readSegment(1)` to retain one image or pass
`readAll=true` on the initial read. Check success before accessing data.

## Manuals

- [MATLAB API user guide](../manuals/NFX-MATLAB-Guide.tex)
- [Build and installation](../manuals/NFX-Build.tex)
- [Native API user guide](../manuals/NFX-Native-Guide.tex)
- [Software requirements](../manuals/NFX-Requirements.tex)
- [MATLAB test plan](../manuals/NFX-MATLAB-Test-Plan.tex)
- [Native test plan](../manuals/NFX-Native-Test-Plan.tex)
- [Unit test coverage](../manuals/NFX-Coverage.tex)

The source ZIP includes native build inputs and standalone CTest programs.
Use the matching [Git checkout](https://github.com/mdegan2020/NFX)
for the full MATLAB regression suite, LaTeX sources and packaging tools.
The file `release.json` identifies the revision and hashes of packaged files.
