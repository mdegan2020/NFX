function value = waveletBackend(preference, region, precision)
    %waveletBackend - Resolve the C8 reader before any decoding begins
    value = char(preference);
    if nargin < 2, region = false; end
    if strcmp(value, 'matlab'), return; end
    extended = nargin > 2 && precision > 8 && precision < 16;
    if ~strcmp(value, 'mex') && nfx.internal.hasNativeReader() && ...
            (~extended || supportsPrecision(true))
        value = 'native';
    elseif ((~region && nfx.internal.hasOpenJPEGMex()) || ...
            (region && nfx.internal.hasOpenJPEGRegions())) && ...
            (~extended || supportsPrecision(false))
        value = 'mex';
    elseif strcmp(value, 'auto')
        value = 'matlab';
    elseif extended
        value = 'unavailable';
    end
end

function available = supportsPrecision(reader)
    % Pre-M11 gateways can still decode ordinary 8- and 16-bit imagery.
    try
        if reader
            available = isequal(nfx.internal.readerMex('extendedPrecision'), true);
        else
            available = isequal(nfx.internal.openjpegMex('extendedPrecision'), true);
        end
    catch
        available = false;
    end
end
