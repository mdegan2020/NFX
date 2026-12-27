function [pixels, status] = readNCRegion(fid, source, area, options, decoder)
    %readNCRegion - Seek to each touched block, keeping B/F/T order
    pixels = zeros(0, 0, 'uint8');
    status = nfx.internal.readStatus();
    entry = source.entry; h = entry.header; l = entry.layout;
    height = h.nppbv; width = h.nppbh;
    first = floor(([area(1) area(3)] - 1) ./ [height width]);
    last = floor(([area(2) area(4)] - 1) ./ [height width]);
    frameBytes = height * width * l.bands * (l.nbpp / 8);
    stride = frameBytes * source.frames;
    skip = 0; frames = source.frames;
    if isfield(options, 'Frame')
        skip = (double(options.Frame) - 1) * frameBytes;
        frames = 1;
        entry.layout.imode = 'B';
    end
    bytes = frameBytes * frames;
    if prod(last - first + 1) * bytes > options.MaxBytes
        status.code = 'ResourceLimit';
        status.message = 'The selected NC blocks exceed MaxBytes.';
        return
    end
    outRows = area(2) - area(1) + 1;
    outCols = area(4) - area(3) + 1;
    output = outRows * outCols * l.bands * frames * l.nbpp / 8;
    nfx.internal.warnMemory(output + 3 * bytes, options.MemoryWarningBytes);
    type = 'uint8';
    if l.nbpp == 16, type = 'uint16'; end
    result = zeros(outRows, outCols, l.bands, frames, type);
    % Supply the regular checked decoder with the significant dimensions
    % of this block, including partial right and bottom edges.
    entry.location.dataOffset = 0;
    entry.location.dataLength = bytes;
    entry.layout.nbpr = 1;
    entry.layout.nbpc = 1;
    for row = first(1):last(1)
        y = row * height;
        rows = max(area(1), y + 1):min(area(2), y + height);
        entry.layout.nrows = min(height, l.nrows - y);
        for col = first(2):last(2)
            x = col * width;
            cols = max(area(3), x + 1):min(area(4), x + width);
            entry.layout.ncols = min(width, l.ncols - x);
            offset = (row * l.nbpr + col) * stride + skip;
            raw = nfx.internal.readRange(fid, source.entry.location.dataOffset + offset, bytes);
            [block, ok, status] = nfx.internal.readNC( ...
                raw, entry, frames, flintmax, decoder);
            if ~ok
                status.offset = status.offset + offset;
                return
            end
            result(rows - area(1) + 1, cols - area(3) + 1, :, :) = ...
                block(rows - y, cols - x, :, :);
        end
    end
    pixels = result;
end
