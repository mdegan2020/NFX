function [pixels, ok, status] = readWaveletRegion(source, snapshot, area, options, decoder)
    %readWaveletRegion - Decode a JPEG2000 chip on the specified resolution grid
    pixels = zeros(0, 0, 'uint8'); ok = false;
    deferred = ~isempty(source.path);
    if deferred
        entry = source.entry; l = entry.layout;
        dimensions = [l.nrows l.ncols l.bands];
        precision = l.nbpp;
        total = entry.location.dataLength;
        [profile, valid, status] = readJPEG2000Profile(entry, source.j2klra, total);
        if ~valid, return; end
    else
        dimensions = snapshot.info.dimensions;
        precision = snapshot.info.precision;
        profile = snapshot.profile;
        total = numel(snapshot.codestream);
        status = nfx.internal.readStatus();
    end
    if min(dimensions(1:2)) < 32 || prod(ceil(dimensions(1:2) / 1024)) > 65535
        status.code = 'MalformedFile';
        status.message = 'Invalid JPEG2000 image size or tile count.'; return
    end
    backend = nfx.internal.waveletBackend(decoder.jpeg2000Backend, true, precision);
    if strcmp(backend, 'unavailable') || ...
            (strcmp(backend, 'native') && ~nfx.internal.hasNativeReader()) || ...
            (strcmp(backend, 'mex') && ~nfx.internal.hasOpenJPEGRegions())
        status.code = 'MissingDependency';
        status.message = 'Rebuild the requested JPEG2000 MEX for region support.';
        return
    end
    % Tile origins align at all six supported resolution levels.
    span = 1024 / 2 ^ area(5);
    first = floor(([area(1) area(3)] - 1) / span);
    last = floor(([area(2) area(4)] - 1) / span);
    region = area - [repelem(first * span, 2) 0];
    subset = struct('dimensions', dimensions, 'precision', precision, ...
        'profile', profile, 'first', first, 'last', last, 'total', total, ...
        'backend', backend, 'threads', decoder.jpeg2000Threads, ...
        'area', area, 'threshold', options.MemoryWarningBytes);
    subset.indexed = deferred && isfield(source, 'directory') && source.directory.ready;
    if subset.indexed, subset.directory = source.directory; end
    if deferred
        read = @(fid) prepareStream(fid, entry.location.dataOffset, ...
            snapshot, subset, options.MaxBytes);
        [data, valid, status] = nfx.internal.loadImageSource(source, options.MaxBytes, read);
        if ~valid, return; end
    else
        [data, status] = prepareStream([], 0, snapshot, subset, flintmax);
        if ~strcmp(status.code, 'OK'), return; end
    end
    [decoded, ok, child] = nfx.internal.decodeJPEG2000(data, backend, ...
        decoder.jpeg2000Threads, options.MaxPixels, region, precision);
    if ~ok
        status.code = child.code; status.message = child.message; return
    end
    if ~isequal(size(decoded, 1:3), ...
            [area(2)-area(1)+1 area(4)-area(3)+1 dimensions(3)]) || ...
            ~isa(decoded, sprintf('uint%d', 8 * ceil(precision / 8))) || ndims(decoded) > 3
        ok = false;
        status.code = 'MalformedFile';
        status.message = 'JPEG2000 decoded samples disagree with the requested region.';
        return
    end
    pixels = decoded;
end

function [stream, status] = prepareStream(fid, base, snapshot, spec, maxBytes)
    % Preserve the original stream when every tile intersects. For a
    % smaller window, fetch complete parts using the validated TLM. No
    % entropy coding, resampling or permanent edits occur here.
    stream = zeros(1, 0, 'uint8');
    status = nfx.internal.readStatus(); status.offset = 0;
    total = spec.total;
    allTiles = ~any(spec.first) && all(spec.last + 1 == ceil(spec.dimensions(1:2) / 1024));
    try
        if allTiles && ~spec.indexed
            checkBudget(total, maxBytes);
            warnBuffers(spec, total, 0);
            if isempty(fid)
                stream = snapshot.codestream;
            else
                data = nfx.internal.readRange(fid, base, total);
                info = inspectJPEG2000(data, spec.profile);
                checkShape(info, spec);
                stream = data;
            end
            return
        end
        epje = strcmp(spec.profile, 'EPJE');
        tileCount = prod(ceil(spec.dimensions(1:2) / 1024));
        if isempty(fid)
            info = snapshot.info;
            directory.prefix = jpeg2000Main(snapshot.codestream, info, epje, [], []);
            directory.lengths = info.tlm(:, 2).';
            directory.offsets = info.main_end + [0 cumsum(directory.lengths(1:end-1))];
            getBytes = @(offset, n) snapshot.codestream(offset + 1:offset + n);
        else
            getBytes = @(offset, n) nfx.internal.readRange(fid, base + offset, n);
            if spec.indexed
                directory = spec.directory;
            else
                [directory, spec.threshold] = waveletDirectory(getBytes, spec, maxBytes);
            end
        end
        across = ceil(spec.dimensions(2) / 1024);
        rows = spec.first(1):spec.last(1);
        columns = spec.first(2):spec.last(2);
        ids = reshape((rows.' * across + columns).', 1, []);
        parts = 1 + 5 * epje;
        selected = reshape(ids.' + (0:parts-1) * tileCount + 1, 1, []);
        lengths = directory.lengths(selected);
        % Only a fresh main-header scan has consumed the first SOT.
        reuseSOT = ~isempty(fid) && ~spec.indexed;
        bytes = sum(lengths) + 2;
        if reuseSOT, bytes = bytes + directory.cost - 2 * (selected(1) == 1); end
        checkBudget(bytes, maxBytes);
        require(isequal(getBytes(total - 2, 2), uint8([255 217])), 'Missing JPEG2000 EOC.');
        warnBuffers(spec, directory.offsets(1) + sum(lengths) + 2, max(lengths));
        localIDs = repmat(0:numel(ids)-1, 1, parts);
        main = jpeg2000Main(directory.prefix, [], epje, localIDs, lengths);
        shape = min(spec.dimensions(1:2), (spec.last + 1) * 1024) - spec.first * 1024;
        main(9:16) = [bigEndian(shape(2), 4) bigEndian(shape(1), 4)];
        data = zeros(1, numel(main) + sum(lengths) + 2, 'uint8');
        data(1:numel(main)) = main;
        at = numel(main);
        for k = 1:numel(selected)
            index = selected(k);
            status.offset = directory.offsets(index);
            if index == 1 && reuseSOT
                part = [uint8([255 144]) getBytes(status.offset + 2, lengths(k) - 2)];
            else
                part = getBytes(status.offset, lengths(k));
            end
            % Check the original SOT before changing Isot. The standard
            % inspector checks Psot, part order, PLT and packet counts.
            require(isequal(part(1:6), [uint8([255 144 0 10]) ...
                bigEndian(mod(index - 1, tileCount), 2)]), 'TLM disagrees with source SOT.');
            part(5:6) = bigEndian(localIDs(k), 2);
            data(at + 1:at + lengths(k)) = part;
            at = at + lengths(k);
        end
        status.offset = 0;
        data(end-1:end) = uint8([255 217]);
        inspectJPEG2000(data, spec.profile);
        stream = data;
    catch ex
        if strcmp(ex.identifier, 'nfx:MemoryUsage'), rethrow(ex); end
        if any(strcmp(ex.identifier, {'nfx:ReadSeek', 'nfx:ReadShort'}))
            status.code = 'IOError';
        elseif strcmp(ex.identifier, 'nfx:RegionBudget') || nfx.internal.isAllocationFailure(ex)
            status.code = 'ResourceLimit';
        else
            status.code = 'MalformedFile';
        end
        status.message = ex.message;
    end
end

function warnBuffers(spec, encoded, scratch)
    grid = min((spec.last + 1) * 1024, spec.dimensions(1:2)) - spec.first * 1024;
    dims = [grid spec.dimensions(3)];
    area = spec.area;
    values = (area(2)-area(1)+1) * (area(4)-area(3)+1) * dims(3);
    workspace = nfx.internal.waveletMemory(dims, strcmp(spec.backend, 'native'), spec.threads);
    nfx.internal.warnMemory(encoded + scratch + workspace + ...
        values * ceil(spec.precision / 8), spec.threshold);
end

function checkShape(info, spec)
    require(isequal(info.dimensions, spec.dimensions) && info.precision == spec.precision, ...
        'JPEG2000 geometry disagrees with the image subheader.');
end

function checkBudget(count, maximum)
    if count > maximum
        error('nfx:RegionBudget', 'JPEG2000 region bytes exceed MaxBytes.');
    end
end

function bytes = bigEndian(value, width)
    bytes = uint8(mod(floor(value ./ 256 .^ (width-1:-1:0)), 256));
end

function require(condition, message)
    if ~condition, error('nfx:JPEG2000Structure', '%s', message); end
end
