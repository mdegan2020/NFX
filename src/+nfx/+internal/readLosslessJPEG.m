function [pixels, info, ok, status] = readLosslessJPEG(data, entry, maxPixels, decoder, area)
    %readLosslessJPEG - Decode significant samples in intersecting C5/M5 blocks
    pixels = zeros(0, 0, 'uint8'); info = struct(); ok = false;
    status = nfx.internal.readStatus();
    status.scope = 'image'; status.offset = 0; status.pixels_complete = false;
    l = entry.layout;
    if nargin < 5, area = [1 l.nrows 1 l.ncols 0]; end
    if (area(2) - area(1) + 1) * (area(4) - area(3) + 1) * l.bands > maxPixels
        status.code = 'ResourceLimit';
        status.message = 'Decoded image samples exceed MaxPixels.';
        return
    end
    [blocks, info, status] = nfx.internal.indexJPEG(data, entry);
    if ~strcmp(status.code, 'OK'), return; end
    [pixels, ok, status] = nfx.internal.decodeJPEGRegion( ...
        data, blocks, info, area, maxPixels, decoder, [0 0 info.down info.across]);
end
