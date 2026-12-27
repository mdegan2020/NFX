function source = prepareReaderWorkload(folder, options)
    %prepareReaderWorkload - Prepare outside all measurement boundaries
    if strlength(options.Corpus) > 0
        manifest = jsondecode(fileread(options.Corpus));
        assert(ismember(manifest.version, [1 2]), 'Expected a v1 or v2 reader corpus.');
        ref = manifest.files(options.FileIndex);
        if iscell(ref), ref = ref{1}; end
        assert(~isfield(ref, 'expect') || ~strcmp(ref.expect, 'reject'), ...
            'benchmark:Rejected', 'Choose a positive corpus case for timing.');
        source.path = fullfile(fileparts(options.Corpus), ref.file);
        assert(strcmp(readerDigest(source.path), ref.sha256), ...
            'benchmark:File', 'Input digest mismatch.');
        images = ref.images;
        if ~iscell(images), images = num2cell(images); end
        images = reshape(images, 1, []);
        source.hashes = cellfun(@(s) s.pixels, images, UniformOutput=false);
        source.classes = cellfun(@(s) s.pixelClass, images, UniformOutput=false);
        dims = cellfun(@(s) [s.rows s.columns s.bands s.frames], ...
            images, UniformOutput=false);
        source.shape = vertcat(dims{:});
        source.profiles = cellfun(@(s) s.profile, images, UniformOutput=false);
    else
        source.path = fullfile(folder, 'benchmark.ntf');
        source.hashes = cell(1, options.Segments);
        source.classes = repmat({'uint16'}, 1, options.Segments);
        source.shape = repmat([options.Shape 1 1], options.Segments, 1);
        source.profiles = repmat({char(options.Profile)}, 1, options.Segments);
        header = nfx.FileHeader(ostaid='NFXPERF', fsclas='U', fdt='20261014120000');
        file = nfx.File(header=header);
        rng = RandStream('mt19937ar', 'Seed', 724);
        for k = 1:options.Segments
            data = makePixels(rng, options.Shape, k);
            source.hashes{k} = readerDigest(data);
            h = nfx.ImageHeader(iid1=sprintf('IMAGE%03d', k), isclas='U', ...
                idatim='20261014120000', irep='MONO', icat='VIS');
            image = nfx.ImageSegment(data, header=h);
            if ~strcmp(options.Profile, 'NC')
                image = image.compress(options.OpenJPEG, ...
                    Profile=options.Profile, Threads=options.EncoderThreads);
            end
            file = file + image;
        end
        file.write(source.path);
        clear file image data
    end
    % Read the physical length table independently, without priming NFX.
    fid = fopen(source.path, 'rb');
    assert(fid >= 0);
    close = onCleanup(@() fclose(fid));
    assert(fseek(fid, 360, 'bof') == 0);
    count = str2double(char(fread(fid, 3, '*uint8').'));
    assert(count == numel(source.hashes) && count > 0);
    fields = char(fread(fid, [16 count], '*uint8').');
    source.bytes = str2double(cellstr(fields(:, 7:16))).';
    assert(all(isfinite(source.bytes)));
    source.digest = readerDigest(source.path);
end

function data = makePixels(rng, shape, index)
    % Deterministic gradient and low-bit noise with bounded setup workspace.
    data = zeros(shape, 'uint16');
    for first = 1:128:shape(1)
        rows = first:min(shape(1), first + 127);
        ramp = rows.' + (1:shape(2)) * 3 + 41 * index;
        noise = randi(rng, [0 63], numel(rows), shape(2));
        data(rows, :) = uint16(mod(ramp + noise, 4096));
    end
end
