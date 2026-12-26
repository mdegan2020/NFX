function value = sourceDecoder(source)
    %sourceDecoder - Resolve deferred preferences, including older MAT-files
    if isfield(source, 'decoder')
        value = source.decoder;
    else
        value = nfx.internal.readerDefaults();
        value.jpeg2000Backend = source.jpeg2000Backend;
        value.jpeg2000Threads = source.jpeg2000Threads;
    end
end
