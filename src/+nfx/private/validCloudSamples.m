function ok = validCloudSamples(pixels, category) %#codegen
    %validCloudSamples - Check original-resolution binary or percentage cloud codes
    percent = size(category, 1) == 1 && strcmp(category, 'CLDPCT');
    ok = true;
    for first = 1:65536:numel(pixels)
        block = pixels(first:min(first + 65535, numel(pixels)));
        if percent
            valid = block <= 100 | block == 253 | block == 254;
        else
            valid = block == 0 | block == 253 | block == 254 | block == 255;
        end
        if ~all(valid(:)), ok = false; return; end
    end
end
