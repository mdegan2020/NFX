function result = gatewayVersions()
    %gatewayVersions - Keep host-only binary probing out of generated code
    result = struct('reader', query(@nfx.internal.readerMex, ...
        nfx.internal.hasNativeReader()), 'openjpeg', ...
        query(@nfx.internal.openjpegMex, nfx.internal.hasOpenJPEGMex()));
end

function result = query(gateway, available)
    result = struct('available', available, 'version', '', 'info', '');
    if ~available, return; end
    try
        result.info = gateway('info');
        result.version = gateway('version');
    catch
        % An earlier compatible gateway can predate the version operation.
    end
end
