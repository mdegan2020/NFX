function [pixels, ok, status] = decodeJPEGRegion(data, blocks, info, area, ...
        maxPixels, decoder, grid)
    %decodeJPEGRegion - Decode a checked frame directory into a chip
    % GRID is [zero-based block row, block column, height, width].
    % Preserve the original geometry for APP6 and edge frame validation.
    pixels = zeros(0, 0, 'uint8'); ok = false;
    status = nfx.internal.readStatus();
    status.scope = 'image'; status.offset = 0; status.pixels_complete = false;
    first = 0; fill = 0; pads = false(1, 0);
    if ~isempty(info.mask)
        first = info.mask.imdatoff;
        if ~isempty(info.mask.tpxcd), fill = info.mask.tpxcd; end
        pads = info.mask.hasPad;
    end
    if nfx.internal.useNativeJPEG(decoder, info.height, info.width)
        origin = grid(1:2) .* [info.height info.width];
        sizeRC = min([info.rows info.columns] - origin, ...
            grid(3:4) .* [info.height info.width]);
        area = area - [repelem(origin, 2) 0];
        args = [sizeRC info.bands 1 info.height info.width info.precision double(info.mode)];
        [pixels, ok, status] = nfx.internal.nativeRead( ...
            'jpeg', data, args, maxPixels, blocks, [first fill decoder.threads], area, pads);
        return
    end
    try
        type = 'uint8';
        if info.precision > 8, type = 'uint16'; end
        result = zeros(area(2) - area(1) + 1, area(4) - area(3) + 1, info.bands, type);
        start = floor(([area(1) area(3)] - 1) ./ [info.height info.width]);
        stop = floor(([area(2) area(4)] - 1) ./ [info.height info.width]);
        for y = start(1):stop(1)
            for x = start(2):stop(2)
                k = y * info.across + x + 1;
                [rows, cols] = nfx.internal.jpegBlockBounds(info, k);
                r = max(rows(1), area(1)):min(rows(end), area(2));
                c = max(cols(1), area(3)):min(cols(end), area(4));
                targetRows = r - area(1) + 1;
                targetCols = c - area(3) + 1;
                j = (y - grid(1)) * grid(4) + x - grid(2) + 1;
                if blocks(2, j) == 0
                    result(targetRows, targetCols, :) = fill;
                    continue
                end
                status.offset = blocks(1, j);
                scan = nfx.internal.inspectJPEGBlock( ...
                    data, status.offset + 1, info, k, false);
                block = nfx.internal.decodeJPEGBlock(data, scan, info.precision);
                % JBP 5.13.4.7. Match the pad code anywhere in the significant
                % block, even if the pixel lies outside the requested chip.
                if ~isempty(pads) && pads(j) && ...
                        ~any(all(block(1:numel(rows), 1:numel(cols), :) == fill, 3), 'all')
                    error('nfx:JPEGFormat', 'No pad pixel in a block flagged by TMR.');
                end
                result(targetRows, targetCols, :) = ...
                    block(r - rows(1) + 1, c - cols(1) + 1, :);
            end
        end
        pixels = result;
        ok = true; status = nfx.internal.readStatus();
    catch exception
        status = nfx.internal.jpegFailure(status, exception);
    end
end
