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
    backend = nfx.internal.waveletBackend(decoder.jpeg2000Backend, true);
    if (strcmp(backend, 'native') && ~nfx.internal.hasNativeReader()) || ...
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
        decoder.jpeg2000Threads, options.MaxPixels, region);
    if ~ok
        status.code = child.code; status.message = child.message; return
    end
    if ~isequal(size(decoded, 1:3), ...
            [area(2)-area(1)+1 area(4)-area(3)+1 dimensions(3)]) || ...
            ~isa(decoded, sprintf('uint%d', precision)) || ndims(decoded) > 3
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
        if allTiles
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
        if isempty(fid)
            info = snapshot.info;
            header = snapshot.codestream(1:info.main_end);
            getBytes = @(offset, n) snapshot.codestream(offset + 1:offset + n);
        else
            getBytes = @(offset, n) nfx.internal.readRange(fid, base + offset, n);
            [header, spec.threshold] = readMainHeader(getBytes, total, maxBytes, spec.threshold);
            info = checkJPEG2000Header(parseJPEG2000Header(header), spec.profile);
            checkShape(info, spec);
            require(info.main_end == numel(header) && ...
                info.main_end + sum(info.tlm(:, 2)) + 2 == total, ...
                'TLM lengths do not cover the JPEG2000 payload.');
        end
        epje = strcmp(spec.profile, 'EPJE');
        across = ceil(spec.dimensions(2) / 1024);
        rows = spec.first(1):spec.last(1);
        columns = spec.first(2):spec.last(2);
        ids = reshape((rows.' * across + columns).', 1, []);
        parts = 1 + 5 * epje;
        selected = reshape(ids.' + (0:parts-1) * info.tile_count + 1, 1, []);
        lengths = reshape(info.tlm(selected, 2), 1, []);
        bytes = info.main_end + sum(lengths) + 2;
        % Reading the main header also consumed the first SOT marker.
        % Reuse those two bytes if the first tile will be fetched below.
        checkBudget(bytes + 2 * (selected(1) ~= 1), maxBytes);
        require(isequal(getBytes(total - 2, 2), uint8([255 217])), 'Missing JPEG2000 EOC.');
        warnBuffers(spec, bytes, max(lengths));
        localIDs = repmat(0:numel(ids)-1, 1, parts);
        main = jpeg2000Main(header, info, epje, localIDs, lengths);
        shape = min(spec.dimensions(1:2), (spec.last + 1) * 1024) - spec.first * 1024;
        main(9:16) = [bigEndian(shape(2), 4) bigEndian(shape(1), 4)];
        data = zeros(1, numel(main) + sum(lengths) + 2, 'uint8');
        data(1:numel(main)) = main;
        at = numel(main);
        offsets = info.main_end + [0; cumsum(info.tlm(1:end-1, 2))];
        for k = 1:numel(selected)
            index = selected(k);
            status.offset = offsets(index);
            if index == 1 && ~isempty(fid)
                part = [uint8([255 144]) getBytes(status.offset + 2, lengths(k) - 2)];
            else
                part = getBytes(status.offset, lengths(k));
            end
            % Check the original SOT before changing Isot. The standard
            % inspector checks Psot, part order, PLT and packet counts.
            require(isequal(part(1:6), [uint8([255 144 0 10]) ...
                bigEndian(info.tlm(index, 1), 2)]), 'TLM disagrees with source SOT.');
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

function [header, threshold] = readMainHeader(getBytes, total, maxBytes, threshold)
    % Length-delimited segments may contain marker-like bytes. Never
    % search for SOT in comment bodies or in compressed sample data.
    require(total >= 6, 'Truncated JPEG2000 header.');
    checkBudget(4, maxBytes);
    parts = {getBytes(0, 2)};
    require(isequal(parts{1}, uint8([255 79])), 'Missing JPEG2000 SOC.');
    at = 2;
    while true
        require(at + 2 <= total - 2, 'Missing JPEG2000 SOT.');
        checkBudget(at + 2, maxBytes);
        marker = getBytes(at, 2);
        if isequal(marker, uint8([255 144])), break; end
        require(marker(1) == 255 && any(marker(2) == [81 82 85 92 100]) && ...
            (at == 2) == (marker(2) == 81), 'Unexpected JPEG2000 main-header marker.');
        require(at + 4 <= total - 2, 'Truncated JPEG2000 marker.');
        checkBudget(at + 4, maxBytes);
        sizeBytes = getBytes(at + 2, 2);
        n = double(sizeBytes) * [256; 1];
        require(n >= 2 && at + 2 + n <= total - 2, 'Invalid JPEG2000 marker length.');
        checkBudget(at + 2 + n, maxBytes);
        % Many comments can make a header larger than the encoded chip.
        % Account for each retained segment and the assembled header.
        if nfx.internal.warnMemory(2 * (at + 2 + n), threshold), threshold = Inf; end
        parts{end+1} = [marker sizeBytes getBytes(at + 4, n - 2)]; %#ok<AGROW>
        at = at + 2 + n;
    end
    header = [parts{:}];
end

function warnBuffers(spec, encoded, scratch)
    grid = min((spec.last + 1) * 1024, spec.dimensions(1:2)) - spec.first * 1024;
    dims = [grid spec.dimensions(3)];
    area = spec.area;
    values = (area(2)-area(1)+1) * (area(4)-area(3)+1) * dims(3);
    workspace = nfx.internal.waveletMemory(dims, strcmp(spec.backend, 'native'), spec.threads);
    nfx.internal.warnMemory(encoded + scratch + workspace + ...
        values * spec.precision / 8, spec.threshold);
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
