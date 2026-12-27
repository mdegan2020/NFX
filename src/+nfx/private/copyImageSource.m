function [count, status] = copyImageSource(input, source, output, threshold)
    %copyImageSource - Copy the same bytes inspected by the structural parsers
    % Rebuild all structural checks, even when the source has a directory.
    % The window lets marker parsers inspect small fields and skip entropy
    % without a separate validation pass or a second read of the payload.
    entry = source.entry; l = entry.layout;
    base = entry.location.dataOffset; total = entry.location.dataLength;
    count = 0;
    chunk = min(total, 2^22);
    if strcmp(l.ic, 'NC')
        [count, status] = copyNC(input, output, source, chunk, threshold);
        return
    end
    if nfx.internal.warnMemory(2 * chunk, threshold), threshold = Inf; end
    threshold = max(0, threshold - 2 * chunk);
    window = zeros(1, 0, 'uint8');
    if nfx.internal.isLosslessJPEG(l.ic)
        [~, ~, status] = jpegRegionPlan(@getBytes, entry, ...
            nfx.internal.jpegLayout(entry), total, threshold, 0, [], true);
    else
        status = checkWavelet(@getBytes, source, threshold);
    end
    if strcmp(status.code, 'OK')
        % An all-omitted M5 can end with a gap after the last mask record.
        getBytes(total, 0);
    end

    function bytes = getBytes(offset, n)
        if offset < count - numel(window) || offset + n > total
            error('nfx:WriteFailed', 'Invalid payload transfer range.');
        end
        if offset + n > count
            % Discard already inspected bytes, retaining any overlap.
            keep = max(0, count - offset);
            tail = window(end - keep + 1:end);
            while count < offset
                copy = min(chunk, offset - count);
                part = nfx.internal.readRange(input, base + count, copy);
                count = count + writeBytes(output, part);
            end
            if count < offset + n
                copy = min(total - count, max(chunk, offset + n - count));
                part = nfx.internal.readRange(input, base + count, copy);
                count = count + writeBytes(output, part);
                window = [tail part];
            else
                window = tail;
            end
        end
        at = offset - count + numel(window);
        bytes = window(at + 1:at + n);
    end
end

function status = checkWavelet(get, source, threshold)
    entry = source.entry; l = entry.layout;
    total = entry.location.dataLength;
    [profile, valid, status] = readJPEG2000Profile(entry, source.j2klra, total);
    status.offset = 0;
    if ~valid, return; end
    dims = [l.nrows l.ncols l.bands];
    if min(dims(1:2)) < 32 || prod(ceil(dims(1:2) / 1024)) > 65535
        status.code = 'MalformedFile'; status.message = 'Invalid JPEG2000 image size or tile count.';
        return
    end
    spec = struct('profile', profile, 'dimensions', dims, 'precision', l.nbpp, ...
        'total', total, 'threshold', threshold);
    try
        [directory, ~, info] = waveletDirectory(get, spec, total);
        for k = 1:numel(directory.offsets)
            status.offset = directory.offsets(k);
            part = parseJPEG2000Part(get, status.offset + 1, ...
                status.offset + directory.lengths(k));
            checkJPEG2000Part(part, k, info);
        end
        status.offset = total - 2;
        if ~isequal(get(total - 2, 2), uint8([255 217]))
            status.code = 'MalformedFile'; status.message = 'Missing JPEG2000 EOC.';
        end
    catch ex
        if ~any(strcmp(ex.identifier, {'nfx:JPEG2000Structure', 'nfx:JPEG2000Profile'}))
            rethrow(ex)
        end
        status.code = 'MalformedFile'; status.message = ex.message;
    end
end

function [count, status] = copyNC(input, output, source, chunk, threshold)
    % Stream aligned rows. Check edge padding independently of sample values.
    count = 0; status = nfx.internal.readStatus();
    entry = source.entry; h = entry.header; l = entry.layout;
    rowBytes = h.nppbh * (l.nbpp / 8);
    planeRows = h.nppbv; planes = source.frames * l.bands;
    rowsPerBlock = planes * planeRows;
    right = (l.ncols - (l.nbpr - 1) * h.nppbh) * (l.nbpp / 8);
    bottom = l.nrows - (l.nbpc - 1) * planeRows;
    padded = right < rowBytes || bottom < planeRows;
    % Bound the double row-index work arrays even for one-byte rows.
    if padded, chunk = min(chunk, 65536 * rowBytes); end
    chunk = chunk - mod(chunk, rowBytes);
    % Allow for row and block indices, arithmetic scratch and selections.
    nfx.internal.warnMemory(2 * chunk + padded * 40 * (chunk / rowBytes), threshold);
    while count < entry.location.dataLength
        n = min(chunk, entry.location.dataLength - count);
        bytes = nfx.internal.readRange(input, entry.location.dataOffset + count, n);
        if padded
            rows = count / rowBytes + (0:n / rowBytes - 1);
            blocks = floor(rows / rowsPerBlock);
            data = reshape(bytes, rowBytes, []);
            last = mod(blocks, l.nbpr) == l.nbpr - 1;
            below = blocks >= (l.nbpc - 1) * l.nbpr & mod(rows, planeRows) >= bottom;
            if (right < rowBytes && any(data(right + 1:end, last), 'all')) || ...
                    (bottom < planeRows && any(data(:, below), 'all'))
                status.code = 'UnsupportedFeature'; status.offset = count;
                status.message = 'Nonzero edge padding is outside the NFX encoding.';
                return
            end
        end
        count = count + writeBytes(output, bytes);
    end
end
