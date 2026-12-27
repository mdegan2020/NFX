function checkReaderCorpus(manifest, folder, backend)
    %checkReaderCorpus - Compare independently recorded files and native samples
    spec = jsondecode(fileread(manifest));
    assert((isequal(spec.version, 1) || isequal(spec.version, 2)) && ...
        (isstruct(spec.files) || iscell(spec.files)) && ...
        ~isempty(spec.files) && ~isempty(spec.producer), ...
        'oracle:Manifest', 'Expected a nonempty v1 or v2 reader corpus.');
    for k = 1:numel(spec.files)
        ref = item(spec.files, k);
        assert(ischar(ref.file) && ~any(strcmp(ref.file, {'.','..'})) && ...
            ~isempty(regexp(ref.file, '^[^/\\:]+$', 'once')), ...
            'oracle:Manifest', 'Use image files next to the manifest.');
        expect = 'exact';
        if spec.version == 2 && isfield(ref, 'expect')
            expect = ref.expect;
            assert(ischar(expect) && any(strcmp(expect, ...
                {'exact', 'semantic', 'read', 'reject'})), ...
                'oracle:Manifest', 'Unknown expectation in %s.', ref.file);
        end
        path = fullfile(fileparts(manifest), ref.file);
        assert(strcmp(readerDigest(path), ref.sha256), ...
            'oracle:File', 'Input digest mismatch for %s.', ref.file);
        checkOne(path, ref, folder, backend, expect);
    end
end

function out = item(values, k)
    if iscell(values), out = values{k}; else, out = values(k); end
    assert(isstruct(out) && isscalar(out), 'oracle:Manifest', 'Expected an object.');
end

function checkOne(path, ref, folder, backend, expect)
    args = {'Backend', backend};
    if strcmp(backend, 'mex')
        args = {'Backend', 'matlab', 'JPEG2000Backend', 'mex'};
    end
    [file, ok, status] = nfx.File.read(path, args{:});
    if strcmp(expect, 'reject')
        if strcmp(ref.stage, 'pixels')
            assert(ok && ~any([file.images.pixelsLoaded]), 'oracle:Stage', ...
                'Expected valid deferred metadata in %s.', path);
            [file, ok, status] = nfx.File.read(path, args{:}, readAll=true);
        else
            assert(strcmp(ref.stage, 'metadata'), 'oracle:Manifest', ...
                'Unknown rejection stage for %s.', path);
        end
        assert(~ok && isempty(file.images) && strcmp(status.code, ref.code) && ...
            strcmp(status.path, path) && ...
            (~isfield(ref, 'offset') || status.offset == ref.offset) && ...
            (~isfield(ref, 'index') || status.index == ref.index), ...
            'oracle:Rejection', 'Unexpected result for %s, %s at %g.', ...
            path, status.code, status.offset);
        return
    end
    assert(ok, 'oracle:Metadata', '%s, %s', path, status.message);
    assert(~isempty(ref.images), 'oracle:Manifest', 'Expected at least one image.');
    count = numel(ref.images);
    assert(~status.pixels_complete && ~any([file.images.pixelsLoaded]) && ...
        numel(file.images) == count && numel(file.texts) == ref.texts && ...
        numel(file.des) == ref.des && strcmp(file.header.ostaid, ref.ostaid), ...
        'oracle:Metadata', 'Unexpected file metadata in %s.', path);
    header = file.header;
    offset = header.hl;
    for k = 1:count
        image = file.images(k);
        h = image.header;
        r = item(ref.images, k);
        expected = [r.rows r.columns r.bands r.frames r.abpp r.nbpp];
        actual = [h.nrows h.ncols image.number_bands image.number_frames h.abpp h.nbpp];
        assert(isequal(actual, expected) && strcmp(h.iid1, r.iid1) && ...
            strcmp(h.ic, r.ic), 'oracle:Image', ...
            'Unexpected metadata in %s, image %d.', path, k);
        offset = offset + header.lish(k);
        assert(strcmp(readerDigest(path, offset, header.li(k)), r.stored), ...
            'oracle:Stored', 'Unexpected stored bytes in %s, image %d.', path, k);
        offset = offset + header.li(k);
    end

    deferred = file.images;
    if strcmp(expect, 'exact')
        % Check the complete metadata-only rewrite independently in both
        % modes, before the subsequent eager reference read warms any codec.
        output = [tempname(folder) '.ntf'];
        for pass = [true false]
            file.write(output, PassThrough=pass);
            assert(strcmp(readerDigest(output), ref.sha256) && ...
                ~any([file.images.pixelsLoaded]), 'oracle:DeferredRewrite', ...
                'Deferred rewrite changed %s (PassThrough=%d).', path, pass);
            delete(output);
        end
    end
    [selected, ok, status] = file.readSegment(count);
    assert(ok, 'oracle:Selection', '%s, %s', path, status.message);
    assert(isequal([selected.images.pixelsLoaded], (1:count) == count));
    checkImage(selected.images(count), item(ref.images, count));
    clear selected
    [file, ok, status] = nfx.File.read(path, args{:}, readAll=true);
    assert(ok && status.pixels_complete && numel(file.images) == count && ...
        all([file.images.pixelsLoaded]), 'oracle:Read', '%s, %s', path, status.message);
    for k = 1:count
        checkImage(file.images(k), item(ref.images, k));
        checkRegion(deferred(k), file.images(k));
    end
    if strcmp(expect, 'read'), return; end
    output = [tempname(folder) '.ntf'];
    file.write(output);
    if strcmp(expect, 'semantic')
        checkOne(output, ref, folder, backend, 'read');
    else
        assert(strcmp(readerDigest(output), ref.sha256), ...
            'oracle:Rewrite', 'Rewriting %s changed its bytes.', path);
    end
    delete(output);
end

function checkRegion(image, loaded)
    pixels = loaded.data;
    rows = [max(1, size(pixels, 1) - 16) size(pixels, 1)];
    cols = [max(1, size(pixels, 2) - 22) size(pixels, 2)];
    expected = pixels(rows(1):end, cols(1):end, :, :);
    [chip, ok, s] = image.readRegion(Rows=rows, Columns=cols, MaxPixels=numel(expected));
    assert(ok && ~s.pixels_complete && ~image.pixelsLoaded && ...
        isa(chip, class(expected)) && isequal(chip, expected), ...
        'oracle:Region', 'Region mismatch for %s, %s', image.header.iid1, s.message);
end

function checkImage(image, ref)
    data = image.data;
    assert(isequal(size(data, 1:4), [ref.rows ref.columns ref.bands ref.frames]) && ...
        isa(data, ref.pixelClass) && strcmp(readerDigest(data), ref.pixels), ...
        'oracle:Pixels', 'Native pixel mismatch for %s.', ref.iid1);
    if isfield(ref, 'padMask') && ~isempty(ref.padMask)
        assert(strcmp(readerDigest(uint8(image.padMask())), ref.padMask), ...
            'oracle:PadMask', 'Invalid JPEG pad mask for %s.', ref.iid1);
    end
    if strcmp(ref.ic, 'NC')
        assert(isempty(image.compression) && strcmp(ref.profile, 'NC'));
    else
        snapshot = image.compression;
        assert(strcmp(snapshot.profile, ref.profile) && ...
            strcmp(readerDigest(snapshot.codestream), ref.stored), ...
            'oracle:Snapshot', 'Compressed data mismatch for %s.', ref.iid1);
    end
end
