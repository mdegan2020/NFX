function [directory, slice, status, selected, threshold] = jpegRegionPlan( ...
        get, entry, info, budget, threshold, workspace, select, verify)
    %jpegRegionPlan - Locate sequential frames or check a direct M5 mask
    % An empty selection builds a reusable directory for the entire image.
    % Ordinary sequential reads retain just the requested frames instead.
    % A structural copy scans every stored frame, including BMR-addressed
    % frames, without retaining a second table of offsets or frame bytes.
    if nargin < 8, verify = false; end
    directory = nfx.internal.emptyImageDirectory();
    slice = [];
    status = nfx.internal.readStatus(); status.offset = 0;
    count = info.across * info.down;
    total = entry.location.dataLength;
    masked = strcmp(entry.layout.ic, 'M5');
    selected = [];
    prepare = isempty(select);
    lastFrame = count;
    if ~prepare, lastFrame = select.last; end
    start = 0; n = 0; direct = false; stored = count;
    try
        if masked
            require(total >= 10, 'Truncated image data mask.');
            checkBudget(10, budget);
            directory.prefix = get(0, 10);
            [header, n] = nfx.internal.jpegMaskHeader(directory.prefix, info, total);
            checkBudget(n, budget);
            start = header.imdatoff;
            direct = header.bmrlnth ~= 0;
        end
        directory.first = start;
        % Exclude the unused gap after a mask. Bound sequential scans
        % before allocating anything proportional to the declared grid.
        if ~direct
            require(40 * count <= total - start, 'JPEG data cannot cover the declared blocks.');
            if prepare
                checkBudget(n + total - start, budget);
            else
                checkBudget(n + 40 * lastFrame, budget);
            end
        end
        tables = workspace + 2 * n + (18 * masked + 52 * (direct && ~verify) + ...
            16 * (prepare && ~direct && ~verify)) * count;
        if nfx.internal.warnMemory(tables, threshold), threshold = Inf; end
        if masked
            mask = nfx.internal.readImageMask([directory.prefix get(10, n - 10)], info, total);
            stored = count - nnz(mask.omitted);
            directory.hasPad = mask.hasPad;
            directory.fill = mask.tpxcd;
        end
        require(stored * 40 <= total - start && ...
            (masked || info.rows * info.columns * info.bands <= 8 * total), ...
            'JPEG data cannot cover the declared blocks.');
        if ~prepare, selected = select.blocks(); end
        if direct && ~verify
            indices = find(~mask.omitted);
            edges = [mask.bmr(indices) total - start];
            require(edges(1) == 0 && all(diff(edges) >= 40) && ...
                (~any(mask.hasPad) || all(mask.bmr(mask.hasPad) == mask.tmr(mask.hasPad))), ...
                'Invalid JPEG block or pad mask offsets.');
            directory.offsets = start + mask.bmr;
            directory.lengths = zeros(1, count);
            directory.lengths(indices) = diff(edges);
            checkApp = stored > 0 && ~any(selected == indices(1));
            directory.cost = n + 29 * checkApp;
            checkBudget(directory.cost + sum(directory.lengths(selected)), budget);
            if checkApp
                status.offset = start;
                nfx.internal.inspectJPEGBlock(get(start, 29), 1, info, indices(1), true, true);
            end
            return
        end
        limit = min(total, budget + start - n);
        chunk = min(2^23, max(2^16, 16 * info.height * info.width * info.bands));
        scanLimit = struct('budget', limit, 'total', total, 'chunk', chunk, ...
            'low', max(40, min(chunk / 2, ceil(1.25 * (total - start) / count))), ...
            'threshold', threshold, 'tables', tables);
        window = zeros(1, 0, 'uint8');
        if prepare && ~verify
            directory.offsets = zeros(1, count);
            directory.lengths = zeros(1, count);
        elseif ~prepare
            parts = cell(1, numel(selected));
            blocks = zeros(4, numel(selected));
            offsets = zeros(1, numel(selected));
        end
        at = 1; pos = numel(directory.prefix); offset = start; j = 1;
        for k = 1:lastFrame
            status.offset = offset;
            if direct
                if mask.omitted(k), continue; end
                require(mask.bmr(k) == offset - start, ...
                    'Block mask offset disagrees with JPEG block position.');
            end
            if masked && mask.hasPad(k)
                require(mask.tmr(k) == offset - start, ...
                    'Pad mask offset disagrees with JPEG block position.');
            end
            [scan, stop, window, at, scanLimit] = nextFrame(get, window, at, ...
                offset, pos, scanLimit, info, k, offset == start);
            used = stop - at + 1;
            if prepare && ~verify
                directory.offsets(k) = offset;
                directory.lengths(k) = used;
            elseif ~prepare && k == selected(j)
                offsets(j) = offset;
                blocks(:, j) = [pos; used; scan.rows; scan.columns];
                if nfx.internal.warnMemory(tables + pos + used + numel(window), scanLimit.threshold)
                    scanLimit.threshold = Inf;
                end
                parts{j} = window(at:stop);
                pos = pos + used;
                j = j + 1;
            end
            at = stop + 1;
            offset = offset + used;
        end
        status.offset = offset;
        require((count - lastFrame) * 40 <= total - offset && ...
            (lastFrame ~= count || offset == total), 'Inconsistent JPEG payload length.');
        if prepare
            directory.cost = n + total - start;
        else
            clear window
            nfx.internal.warnMemory(tables + 2 * pos, scanLimit.threshold);
            slice = struct('data', [directory.prefix parts{:}], ...
                'offsets', offsets, 'blocks', blocks);
        end
    catch ex
        if any(strcmp(ex.identifier, {'nfx:ReadSeek', 'nfx:ReadShort', 'nfx:MemoryUsage', 'nfx:WriteFailed'}))
            rethrow(ex)
        elseif strcmp(ex.identifier, 'nfx:RegionBudget')
            status.code = 'ResourceLimit'; status.message = ex.message;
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

function checkBudget(required, available)
    if required > available, error('nfx:RegionBudget', 'JPEG scan exceeds MaxBytes.'); end
end

function require(condition, message)
    if ~condition, error('nfx:JPEGFormat', '%s', message); end
end
