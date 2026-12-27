function [pixels, status] = readJPEGRegion(fid, source, area, options, decoder)
    %readJPEGRegion - Stage only touched SOF3 frames for either decoder
    pixels = zeros(0, 0, 'uint8');
    status = nfx.internal.readStatus(); status.offset = 0;
    entry = source.entry;
    indexed = isfield(source, 'directory') && source.directory.ready;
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
    if touched == count && ~indexed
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
        workspace = buffers + 80 * touched;
        threshold = options.MemoryWarningBytes;
        rows = first(1):last(1); cols = first(2):last(2);
        select.last = last(1) * info.across + last(2) + 1;
        select.blocks = @() reshape((rows.' * info.across + cols + 1).', 1, []);
        slice = [];
        if indexed
            directory = source.directory;
            % A retained directory gives an exact byte cost. Check it in
            % bounded rows before warning or allocating selection tables.
            if budget < total
                required = 0;
                for row = rows
                    required = required + sum(directory.lengths(row * info.across + cols + 1));
                    if required > budget, status = tooLarge(status); return; end
                end
            end
            if nfx.internal.warnMemory(workspace, threshold), threshold = Inf; end
            selected = select.blocks();
        else
            [directory, slice, status, selected, threshold] = jpegRegionPlan( ...
                get, entry, info, budget, threshold, workspace, select);
            if ~strcmp(status.code, 'OK'), return; end
        end
        if masked
            info.mask = struct('imdatoff', 10, 'tpxcd', directory.fill, ...
                'hasPad', directory.hasPad(selected));
        end
        if ~isempty(slice)
            data = slice.data; offsets = slice.offsets; blocks = slice.blocks;
        else
            sizes = directory.lengths(selected);
            nfx.internal.warnMemory(workspace + sum(sizes) + max(sizes) + ...
                16 * numel(directory.offsets) + numel(directory.hasPad), threshold);
            offsets = directory.offsets(selected);
            blocks = zeros(4, touched);
            pos = numel(directory.prefix);
            data = zeros(1, pos + sum(sizes), 'uint8');
            data(1:pos) = directory.prefix;
            for j = find(sizes > 0)
                status.offset = offsets(j);
                bytes = get(status.offset, sizes(j));
                [scan, used] = nfx.internal.inspectJPEGBlock(bytes, 1, info, ...
                    selected(j), status.offset == directory.first);
                require(used == sizes(j), 'Directory disagrees with JPEG block length.');
                blocks(:, j) = [pos; used; scan.rows; scan.columns];
                data(pos+1:pos+used) = bytes;
                pos = pos + used;
            end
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
        else
            status = nfx.internal.jpegFailure(status, ex);
        end
    end
end

function status = tooLarge(status)
    status.code = 'ResourceLimit';
    status.message = 'The selected JPEG data exceeds MaxBytes.';
end

function require(condition, message)
    if ~condition, error('nfx:JPEGFormat', '%s', message); end
end
