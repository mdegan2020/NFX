function [blocks, info, status] = indexJPEG(data, entry)
    %indexJPEG - Check the mask, block geometry and SOI..EOI framing
    blocks = zeros(4, 0);
    status = nfx.internal.readStatus();
    status.scope = 'image'; status.offset = 0; status.pixels_complete = false;
    l = entry.layout;
    info = nfx.internal.jpegLayout(entry);
    info.mask = [];
    count = l.nbpr * l.nbpc;
    masked = strcmp(l.ic, 'M5');
    try
        if masked
            mask = nfx.internal.readImageMask(data, info);
            info.mask = mask;
            first = mask.imdatoff;
            stored = count - nnz(mask.omitted);
        else
            first = 0;
            stored = count;
        end
        % Each stored block includes SOF3, DHT, SOS and at least one
        % Huffman bit per sample. Reject impossible plans up front.
        if stored * 40 > numel(data) - first || ...
                (~masked && l.nrows * l.ncols * l.bands > 8 * numel(data))
            error('nfx:JPEGFormat', 'JPEG data cannot cover the declared blocks.');
        end
        blocks = zeros(4, count);
        info.predictors = zeros(1, count);
        info.pointTransforms = zeros(1, count);
        info.restartIntervals = zeros(1, count);
        pos = first;
        for k = 1:count
            status.offset = pos;
            if masked
                if mask.omitted(k), continue; end
                if (~isempty(mask.bmr) && mask.bmr(k) ~= pos - first) || ...
                        (mask.hasPad(k) && mask.tmr(k) ~= pos - first)
                    error('nfx:JPEGFormat', 'Mask offset disagrees with JPEG block position.');
                end
            end
            [scan, last] = nfx.internal.inspectJPEGBlock(data, pos + 1, info, k, pos == first);
            blocks(:, k) = [pos; last - pos; scan.rows; scan.columns];
            info.predictors(k) = scan.predictor;
            info.pointTransforms(k) = scan.point;
            info.restartIntervals(k) = scan.restart;
            pos = last;
        end
        if pos ~= numel(data)
            status.offset = pos;
            error('nfx:JPEGFormat', 'Extra data after the final JPEG block.');
        end
        info.offsets = blocks(1, :);
        info.lengths = blocks(2, :);
        if masked, info.offsets(mask.omitted) = NaN; end
    catch exception
        status = nfx.internal.jpegFailure(status, exception);
    end
end
