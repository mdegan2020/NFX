function [pixels, ok, status] = readImageRegion(source, retained, snapshot, options)
    %readImageRegion - Read an independent array without realizing a segment
    pixels = zeros(0, 0, 'uint8'); ok = false;
    deferred = ~isempty(source.path);
    l = source.entry.layout;
    if deferred
        shape = [l.nrows l.ncols l.bands source.frames];
        wavelet = strcmp(l.ic, 'C8');
        width = ceil(l.nbpp / 8);
    else
        shape = size(retained, 1:4);
        wavelet = ~isempty(snapshot);
        width = 1 + isa(retained, 'uint16');
    end
    [area, samples, decoder, status] = regionPlan(source, shape, options, wavelet);
    if ~strcmp(status.code, 'OK'), return; end
    if ~deferred && area(5) == 0
        nfx.internal.warnMemory(samples * width, options.MemoryWarningBytes);
        try
            if isfield(options, 'Frame')
                pixels = retained(area(1):area(2), area(3):area(4), :, options.Frame);
            else
                pixels = retained(area(1):area(2), area(3):area(4), :, :);
            end
            ok = true;
        catch exception
            if ~nfx.internal.isAllocationFailure(exception), rethrow(exception); end
            status.code = 'ResourceLimit'; status.message = exception.message;
        end
        return
    end
    if wavelet
        [pixels, ok, status] = readWaveletRegion(source, snapshot, area, options, decoder);
        status.path = source.path; status.index = source.index; status.scope = 'image';
        if area(5) > 0, return; end
    else
        status.offset = source.entry.location.dataOffset;
        if strcmp(decoder.backend, 'native') && ~nfx.internal.hasNativeReader()
            status.code = 'MissingDependency';
            status.message = 'Run buildNativeReader or select Backend="matlab".';
            return
        end
        if nfx.internal.isLosslessJPEG(l.ic)
            reader = @(fid) readJPEGRegion(fid, source, area, options, decoder);
        else
            reader = @(fid) readNCRegion(fid, source, area, options, decoder);
        end
        [pixels, ok, status] = nfx.internal.loadImageSource(source, options.MaxBytes, reader);
    end
    if ~ok, return; end
    h = source.entry.header;
    if strcmp(h.icat, 'CLOUD') && ~validCloudSamples(pixels, h.isubcat_text)
        pixels = zeros(0, 0, 'uint8'); ok = false;
        status.code = 'MalformedFile';
        status.message = 'Invalid cloud values in the requested region.';
        return
    end
    if h.abpp < l.nbpp
        stats = pixelStatistics(pixels);
        if (h.pjust == 'R' && stats.bits > h.abpp) || ...
                (h.pjust == 'L' && stats.trailing < l.nbpp - h.abpp)
            pixels = zeros(0, 0, 'uint8'); ok = false;
            status.code = 'MalformedFile';
            status.message = 'Source samples disagree with ABPP or PJUST.';
        end
    end
end

function [area, samples, decoder, status] = regionPlan(source, shape, options, wavelet)
    %regionPlan - Project source extents onto the requested sample grid
    area = []; samples = 0;
    status = nfx.internal.readStatus();
    status.scope = 'image'; status.path = source.path; status.index = source.index;
    [decoder, valid] = nfx.internal.readerOptions(options, nfx.internal.sourceDecoder(source));
    if ~valid || ~nfx.internal.validReadLimit(options.MaxPixels) || ...
            ~nfx.internal.validReadLimit(options.MaxBytes) || ...
            ~nfx.internal.validMemoryWarning(options.MemoryWarningBytes)
        status.code = 'InvalidInput';
        status.message = 'Invalid read budget, decoder or thread setting.';
        return
    end
    if any(shape < 1)
        status.code = 'InvalidInput';
        status.message = 'The image has no pixel data.';
        return
    end
    if isfield(options, 'Frame')
        k = options.Frame;
        if ~validValues(k) || ~isscalar(k) || k < 1 || k > shape(4)
            status.code = 'InvalidInput';
            status.message = 'Select one existing, one-based frame.';
            return
        end
        shape(4) = 1;
    end
    rows = [1 shape(1)]; columns = [1 shape(2)];
    if isfield(options, 'Rows'), rows = options.Rows; end
    if isfield(options, 'Columns'), columns = options.Columns; end
    level = options.Reduction;
    if ~validRange(rows, shape(1)) || ~validRange(columns, shape(2)) || ...
            ~validValues(level) || ~isscalar(level) || level < 0 || level > 5
        status.code = 'InvalidInput';
        status.message = ['Use inclusive one-based [first last] source ranges ' ...
            'and an integer Reduction from 0 to 5.'];
        return
    end
    level = double(level);
    if ~wavelet && level > 0
        status.code = 'UnsupportedFeature';
        status.message = 'Positive Reduction requires a JPEG2000 source or snapshot.';
        return
    end
    area = [ceil([double(rows) double(columns)] / 2^level) level];
    samples = (area(2) - area(1) + 1) * (area(4) - area(3) + 1) * prod(shape(3:4));
    if samples > options.MaxPixels
        status.code = 'ResourceLimit';
        status.message = 'Requested region samples exceed MaxPixels.';
    end
end

function ok = validRange(value, limit)
    ok = validValues(value) && isequal(size(value), [1 2]) && ...
        value(1) >= 1 && value(1) <= value(2) && value(2) <= limit;
end

function ok = validValues(value)
    ok = isnumeric(value) && isreal(value) && ~issparse(value) && ...
        all(isfinite(value(:)) & fix(value(:)) == value(:));
end
