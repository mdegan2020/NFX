function [chip, pixels] = nfxGettingStarted()
    %nfxGettingStarted - Write and read a small NITF image
    %   Run this example after installing NFX or adding src to the path.
    %   [CHIP, PIXELS] returns a two-row region and the complete image.
    %   The temporary NITF file is removed when the example finishes.
    %
    %   See also nfx.File.read, nfx.ImageSegment.readRegion, nfx.version

    % Build one unclassified, single-band image with known sample values.
    samples = reshape(uint16(1:24), 4, 6);
    image = nfx.ImageSegment(samples, header=nfx.ImageHeader( ...
        iid1='DEMO', idatim='20260915120000', isclas='U', ...
        irep='MONO', icat='VIS'));
    file = nfx.File(header=nfx.FileHeader( ...
        ostaid='NFXDEMO', fdt='20260915120100', fsclas='U', ...
        ftitle='Getting started with NFX')) + image;

    % Write to a new destination so no existing file is overwritten.
    filename = [tempname '.ntf'];
    file.write(filename);
    cleanup = onCleanup(@() delete(filename));

    % Read the headers first. The pixel payload remains on disk.
    [metadata, ok, status] = nfx.File.read(filename);
    assert(ok, '%s', status.message);
    assert(~metadata.images(1).pixelsLoaded);

    % Row and column limits are one-based and inclusive.
    [chip, ok, status] = metadata.images(1).readRegion( ...
        Rows=[2 3], Columns=[3 5]);
    assert(ok, '%s', status.message);
    assert(isequal(chip, samples(2:3, 3:5)));
    disp(chip)

    % Keep the returned value to retain the complete image in memory.
    [loaded, ok, status] = metadata.readSegment(1);
    assert(ok, '%s', status.message);
    pixels = loaded.images(1).data;
    assert(isequal(pixels, samples));
    fprintf('NFX %s verified all %d samples.\n', nfx.version(), numel(pixels));
end
