function [pixels, info, ok, status] = readLosslessJPEG(data, entry, maxPixels, decoder)
    %readLosslessJPEG - Decode all significant pixels of a C5/M5 image
    pixels = zeros(0, 0, 'uint8'); info = struct(); ok = false;
    status = nfx.internal.readStatus();
    status.scope = 'image'; status.offset = 0; status.pixels_complete = false;
    l = entry.layout;
    if l.nrows * l.ncols * l.bands > maxPixels
        status.code = 'ResourceLimit';
        status.message = 'Decoded image samples exceed MaxPixels.';
        return
    end
    [blocks, info, status] = nfx.internal.indexJPEG(data, entry);
    if ~strcmp(status.code, 'OK'), return; end
    first = 0; fill = 0;
    if ~isempty(info.mask)
        first = info.mask.imdatoff;
        if ~isempty(info.mask.tpxcd), fill = info.mask.tpxcd; end
    end
    if nfx.internal.useNativeJPEG(decoder, info.height, info.width)
        args = [l.nrows l.ncols l.bands 1 info.height info.width l.nbpp double(l.imode)];
        [result, ok, status] = nfx.internal.nativeRead( ...
            'jpeg', data, args, maxPixels, blocks, [first fill decoder.threads]);
        if ~ok, return; end
    else
        [result, ok, status] = decodeBlocks(data, blocks, info, first, fill, status);
        if ~ok, return; end
    end
    try
        % JBP section 5.13.4.7. A non-sentinel TMR designates a block
        % containing actual pad pixels, inside NROWS and NCOLS.
        if ~isempty(info.mask)
            for k = find(info.mask.hasPad)
                status.offset = blocks(1, k);
                [rows, cols] = nfx.internal.jpegBlockBounds(info, k);
                if ~any(all(result(rows, cols, :) == fill, 3), 'all')
                    error('nfx:JPEGFormat', 'No pad pixel in a block flagged by TMR.');
                end
            end
        end
        pixels = result;
        status = nfx.internal.readStatus();
    catch exception
        ok = false; status = nfx.internal.jpegFailure(status, exception);
    end
end

function [result, ok, status] = decodeBlocks(data, blocks, info, first, fill, status)
    result = zeros(0, 0, 'uint8'); ok = false;
    try
        type = 'uint8';
        if info.precision > 8, type = 'uint16'; end
        result = zeros(info.rows, info.columns, info.bands, type);
        for k = 1:size(blocks, 2)
            [rows, cols] = nfx.internal.jpegBlockBounds(info, k);
            if blocks(2, k) == 0
                result(rows, cols, :) = fill;
                continue
            end
            status.offset = blocks(1, k);
            scan = nfx.internal.inspectJPEGBlock( ...
                data, status.offset + 1, info, k, status.offset == first);
            block = nfx.internal.decodeJPEGBlock(data, scan, info.precision);
            result(rows, cols, :) = block(1:numel(rows), 1:numel(cols), :);
        end
        ok = true;
    catch exception
        status = nfx.internal.jpegFailure(status, exception);
    end
end
