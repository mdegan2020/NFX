function [pixels, info, ok, status] = readLosslessJPEG(data, entry, maxPixels, decoder)
    %readLosslessJPEG - Check NITF block framing and decode predictive JPEG
    pixels = zeros(0, 0, 'uint8'); info = struct(); ok = false;
    status = nfx.internal.readStatus();
    status.scope = 'image'; status.offset = 0; status.pixels_complete = false;
    l = entry.layout;
    samples = l.nrows * l.ncols * l.bands;
    if samples > maxPixels
        status.code = 'ResourceLimit';
        status.message = 'Decoded image samples exceed MaxPixels.';
        return
    end
    info = nfx.internal.jpegLayout(entry);
    count = l.nbpr * l.nbpc;
    native = strcmp(decoder.backend, 'native') || ...
        (strcmp(decoder.backend, 'auto') && max(info.width, info.height) <= 65500 && ...
        nfx.internal.hasNativeReader());
    try
        % At least one Huffman bit per sample and one SOF3, DHT and SOS
        % per block. Reject impossible geometry before allocating a plan.
        if count * 40 > numel(data) || samples > 8 * numel(data)
            error('nfx:JPEGFormat', 'JPEG data cannot cover the declared blocks.');
        end
        blocks = zeros(4, count);
        info.predictors = zeros(1, count);
        info.pointTransforms = zeros(1, count);
        info.restartIntervals = zeros(1, count);
        pos = 1;
        for k = 1:count
            status.offset = pos - 1;
            [scan, last] = nfx.internal.inspectJPEGBlock(data, pos, info, k, k == 1);
            blocks(:, k) = [pos - 1; last - pos + 1; scan.rows; scan.columns];
            info.predictors(k) = scan.predictor;
            info.pointTransforms(k) = scan.point;
            info.restartIntervals(k) = scan.restart;
            pos = last + 1;
        end
        if pos ~= numel(data) + 1
            status.offset = pos - 1;
            error('nfx:JPEGFormat', 'Extra data after the final JPEG block.');
        end
        info.offsets = blocks(1, :);
        info.lengths = blocks(2, :);
        if native
            args = [l.nrows l.ncols l.bands 1 info.height info.width l.nbpp double(l.imode)];
            [pixels, ok, status] = nfx.internal.nativeRead( ...
                'jpeg', data, args, maxPixels, blocks);
            return
        end
        type = 'uint8';
        if l.nbpp > 8, type = 'uint16'; end
        result = zeros(l.nrows, l.ncols, l.bands, type);
        for k = 1:count
            status.offset = blocks(1, k);
            scan = nfx.internal.inspectJPEGBlock(data, status.offset + 1, info, k, k == 1);
            block = nfx.internal.decodeJPEGBlock(data, scan, l.nbpp);
            y = floor((k - 1) / info.across) * info.height;
            x = mod(k - 1, info.across) * info.width;
            rows = 1:min(info.height, l.nrows - y);
            cols = 1:min(info.width, l.ncols - x);
            result(y + rows, x + cols, :) = block(rows, cols, :);
        end
        pixels = result;
        ok = true; status = nfx.internal.readStatus();
    catch exception
        status.code = 'MalformedFile';
        if strcmp(exception.identifier, 'nfx:JPEGUnsupported')
            status.code = 'UnsupportedFeature';
        elseif contains(exception.identifier, 'nomem', IgnoreCase=true) || ...
                contains(exception.identifier, 'sizeLimit', IgnoreCase=true)
            status.code = 'ResourceLimit';
        end
        status.message = exception.message;
    end
end
