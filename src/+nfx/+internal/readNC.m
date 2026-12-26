function [pixels, ok, status] = readNC(bytes, entry, frames, maxPixels, decoder)
    %readNC - Select the host or standalone blocked image reader
    layout = entry.layout;
    if strcmp(decoder.backend, 'native') || ...
            (strcmp(decoder.backend, 'auto') && nfx.internal.hasNativeReader())
        h = entry.header;
        args = [layout.nrows layout.ncols layout.bands frames ...
            h.nppbv h.nppbh layout.nbpp double(layout.imode)];
        [pixels, ok, status] = nfx.internal.nativeRead('nc', bytes, args, maxPixels);
    else
        prototype = zeros(0, 0, 'uint8');
        if layout.nbpp == 16, prototype = zeros(0, 0, 'uint16'); end
        [pixels, ok, status] = nfx.internal.readPixels(bytes, entry, maxPixels, prototype);
    end
end
