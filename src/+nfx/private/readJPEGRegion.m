function [pixels, status] = readJPEGRegion(fid, entry, area, options, decoder)
    %readJPEGRegion - Stage only touched SOF3 frames for either decoder
    pixels = zeros(0, 0, 'uint8');
    status = nfx.internal.readStatus(); status.offset = 0;
    info = nfx.internal.jpegLayout(entry);
    info.mask = [];
    first = floor(([area(1) area(3)] - 1) ./ [info.height info.width]);
    last = floor(([area(2) area(4)] - 1) ./ [info.height info.width]);
    grid = [first last - first + 1];
    base = entry.location.dataOffset;
    total = entry.location.dataLength;
    budget = min(total, options.MaxBytes);
    get = @(offset, n) nfx.internal.readRange(fid, base + offset, n);
    masked = strcmp(entry.layout.ic, 'M5');
    count = info.across * info.down;
    touched = prod(grid(3:4));
    workers = 1;
    if nfx.internal.useNativeJPEG(decoder, info.height, info.width)
        workers = min(touched, decoder.threads);
    end
    samples = (area(2)-area(1)+1) * (area(4)-area(3)+1);
    buffers = (samples + workers * info.height * info.width) * ...
        info.bands * ceil(info.precision / 8);
    if touched == count
        if budget < total
            status = tooLarge(status); return
        end
        nfx.internal.warnMemory(total + buffers + count * (104 + 18 * masked), ...
            options.MemoryWarningBytes);
        data = get(0, total);
        [pixels, ~, ~, status] = nfx.internal.readLosslessJPEG( ...
            data, entry, options.MaxPixels, decoder, area);
        return
    end

    try
        prefix = zeros(1, 0, 'uint8');
        start = 0; n = 0;
        stored = count;
        direct = false;
        lastFrame = last(1) * info.across + last(2) + 1;
        if masked
            require(total >= 10, 'Truncated image data mask.');
            if budget < 10, status = tooLarge(status); return; end
            prefix = get(0, 10);
            [header, n] = nfx.internal.jpegMaskHeader(prefix, info, total);
            if budget < n, status = tooLarge(status); return; end
            start = header.imdatoff;
            direct = header.bmrlnth ~= 0;
        end
        % Check a necessary lower bound before creating any arrays sized by
        % the source grid. Each sequential SOI..EOI requires at least 40 bytes.
        if ~direct && budget < total && n + 40 * lastFrame > budget
            status = tooLarge(status); return
        end
        % Include raw mask bytes, expanded tables, frame offsets, selection
        % and decoder plans before materializing even the first directory.
        tables = buffers + 2 * n + 80 * touched + (18 * masked + 42 * direct) * count;
        estimate = tables;
        if ~direct
            budget = min(total, budget + start - n);
            chunk = min(2^23, max(2^16, 16 * info.height * info.width * info.bands));
            estimate = estimate + min(budget - start, chunk + 2 * touched * ...
                info.height * info.width * info.bands * ceil(info.precision / 8));
        end
        threshold = options.MemoryWarningBytes;
        if nfx.internal.warnMemory(estimate, threshold), threshold = Inf; end
        if masked
            mask = nfx.internal.readImageMask([prefix get(10, n - 10)], info, total);
            stored = count - nnz(mask.omitted);
            % Only the ten-byte prefix is carried into the local directory.
            % The decoder receives the selected mask flags separately.
            info.mask = struct('imdatoff', 10, 'tpxcd', mask.tpxcd, 'hasPad', []);
        end
        require(stored * 40 <= total - start && ...
            (masked || info.rows * info.columns * info.bands <= 8 * total), ...
            'JPEG data cannot cover the declared blocks.');
        rows = first(1):last(1); cols = first(2):last(2);
        selected = reshape((rows.' * info.across + cols + 1).', 1, []);
        if masked, info.mask.hasPad = mask.hasPad(selected); end
        if direct
            % The block mask gives exact offsets relative to IMDATOFF.
            indices = find(~mask.omitted);
            edges = [mask.bmr(indices) total - start];
            require(edges(1) == 0 && all(diff(edges) >= 40) && ...
                (~any(mask.hasPad) || all(mask.bmr(mask.hasPad) == mask.tmr(mask.hasPad))), ...
                'Invalid JPEG block or pad mask offsets.');
            lengths = zeros(1, count);
            lengths(indices) = diff(edges);
            sizes = lengths(selected);
            checkApp = stored > 0 && ~any(selected == indices(1));
            if n + sum(sizes) + 29 * checkApp > budget
                status = tooLarge(status); return
            end
            nfx.internal.warnMemory(tables + sum(sizes) + max(sizes), threshold);
            if checkApp
                % SOI plus the mandatory 27-byte APP6 on the first stored frame.
                status.offset = start;
                nfx.internal.inspectJPEGBlock(get(start, 29), 1, info, indices(1), true, true);
            end
        end
        blocks = zeros(4, touched);
        offsets = zeros(1, touched);
        if direct
            data = zeros(1, numel(prefix) + sum(sizes), 'uint8');
            data(1:numel(prefix)) = prefix;
            pos = numel(prefix);
            for j = find(sizes > 0)
                k = selected(j);
                status.offset = start + mask.bmr(k);
                offsets(j) = status.offset;
                bytes = get(status.offset, sizes(j));
                [scan, used] = nfx.internal.inspectJPEGBlock( ...
                    bytes, 1, info, k, status.offset == start);
                require(used == sizes(j), 'Mask offset disagrees with JPEG block length.');
                blocks(:, j) = [pos; used; scan.rows; scan.columns];
                data(pos+1:pos+used) = bytes;
                pos = pos + used;
            end
        else
            % C5 and TMR-only M5 have no block directory. Scan a bounded
            % window up to the last selected frame. Stop before later rows.
            parts = cell(1, touched);
            window = zeros(1, 0, 'uint8');
            scanLimit = struct('budget', budget, 'total', total, 'chunk', chunk, ...
                'low', max(40, min(chunk / 2, ceil(1.25 * (total - start) / count))), ...
                'threshold', threshold, 'tables', tables);
            at = 1; pos = numel(prefix); offset = start; j = 1;
            for k = 1:lastFrame
                status.offset = offset;
                if masked && mask.hasPad(k)
                    require(mask.tmr(k) == offset - start, ...
                        'Pad mask offset disagrees with JPEG block position.');
                end
                [scan, stop, window, at, scanLimit] = nextFrame(get, window, at, ...
                    offset, pos, scanLimit, info, k, offset == start);
                used = stop - at + 1;
                if k == selected(j)
                    offsets(j) = offset;
                    blocks(:, j) = [pos; used; scan.rows; scan.columns];
                    if nfx.internal.warnMemory(tables + pos + used + numel(window), ...
                            scanLimit.threshold)
                        scanLimit.threshold = Inf;
                    end
                    parts{j} = window(at:stop);
                    pos = pos + used;
                    j = j + 1;
                end
                at = stop + 1;
                offset = offset + used;
            end
            require((count - lastFrame) * 40 <= total - offset && ...
                (lastFrame ~= count || offset == total), ...
                'Inconsistent JPEG payload length.');
            clear window
            nfx.internal.warnMemory(tables + 2 * pos, scanLimit.threshold);
            data = [prefix parts{:}];
            clear parts
        end
        [pixels, ok, child] = nfx.internal.decodeJPEGRegion( ...
            data, blocks, info, area, options.MaxPixels, decoder, grid);
        status = child;
        if ~ok
            % Map a compact frame offset back into the original segment.
            j = find(blocks(2, :) > 0 & blocks(1, :) == child.offset, 1);
            if isempty(j), status.offset = 0; else, status.offset = offsets(j); end
        end
    catch ex
        if any(strcmp(ex.identifier, {'nfx:ReadSeek', 'nfx:ReadShort', 'nfx:MemoryUsage'}))
            rethrow(ex)
        elseif strcmp(ex.identifier, 'nfx:RegionBudget')
            status = tooLarge(status);
        else
            status = nfx.internal.jpegFailure(status, ex);
        end
    end
end

function [scan, stop, bytes, at, limit] = nextFrame(get, bytes, at, offset, ...
        retained, limit, info, k, first)
    while true
        available = numel(bytes) - at + 1;
        next = offset + available;
        % Refill before an ordinary frame is likely to straddle the window.
        % A larger frame can still require a retry once its length is known.
        if available >= limit.low || (available >= 40 && next == limit.budget)
            try
                [scan, stop] = nfx.internal.inspectJPEGBlock(bytes, at, info, k, first);
                return
            catch ex
                if ~strcmp(ex.identifier, 'nfx:JPEGTruncated'), rethrow(ex); end
            end
        end
        if next == limit.budget && limit.budget < limit.total
            error('nfx:RegionBudget', 'JPEG scan reached MaxBytes.');
        end
        require(next < limit.total, 'Truncated lossless JPEG frame.');
        % Double the window for unusually large individual frames.
        count = min(limit.budget - next, max(limit.chunk, available));
        % Include both the current window and its replacement. A long COM
        % segment or an unusually large scan can exceed the initial estimate.
        % Concatenating the tail and the new bytes also needs a destination.
        peak = limit.tables + retained + numel(bytes) + (1 + (available > 0)) * ...
            (available + count);
        if nfx.internal.warnMemory(peak, limit.threshold), limit.threshold = Inf; end
        if available
            bytes = [bytes(at:end) get(next, count)];
        else
            bytes = get(next, count);
        end
        at = 1;
    end
end

function status = tooLarge(status)
    status.code = 'ResourceLimit';
    status.message = 'The selected JPEG data exceeds MaxBytes.';
end

function require(condition, message)
    if ~condition, error('nfx:JPEGFormat', '%s', message); end
end
