function available = hasNativeReader()
    %hasNativeReader - Probe the optional gateway before selecting a decoder
    location = which('nfx.internal.readerMex');
    available = ~isempty(location) && exist(location, 'file') == 3;
    if ~available, return; end
    try
        available = isequal(nfx.internal.readerMex('info'), 'nfx-reader/5');
    catch
        % An unloadable or obsolete binary cannot serve the current ABI.
        available = false;
    end
end
