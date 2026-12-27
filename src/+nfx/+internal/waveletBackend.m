function value = waveletBackend(preference, region)
    %waveletBackend - Resolve the C8 reader before any decoding begins
    value = char(preference);
    if nargin < 2, region = false; end
    if strcmp(value, 'auto') || strcmp(value, 'native')
        if nfx.internal.hasNativeReader()
            value = 'native';
        elseif (~region && nfx.internal.hasOpenJPEGMex()) || ...
                (region && nfx.internal.hasOpenJPEGRegions())
            value = 'mex';
        elseif strcmp(value, 'auto')
            value = 'matlab';
        end
    end
end
