function value = waveletBackend(preference)
    %waveletBackend - Resolve the C8 reader before any decoding begins
    value = char(preference);
    if strcmp(value, 'auto') || strcmp(value, 'native')
        if nfx.internal.hasNativeReader()
            value = 'native';
        elseif nfx.internal.hasOpenJPEGMex()
            value = 'mex';
        elseif strcmp(value, 'auto')
            value = 'matlab';
        end
    end
end
