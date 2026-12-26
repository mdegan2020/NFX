function available = hasNativeReader()
    %hasNativeReader - Check for an installed reader binary without loading it
    location = which('nfx.internal.readerMex');
    available = ~isempty(location) && exist(location, 'file') == 3;
end
