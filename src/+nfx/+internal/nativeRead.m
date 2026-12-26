function [pixels, ok, status] = nativeRead(operation, varargin)
    %nativeRead - Call a matching optional gateway, with no fallback on error
    pixels = zeros(0, 0, 'uint8');
    ok = false;
    status = nfx.internal.readStatus();
    status.scope = 'image';
    status.offset = 0;
    status.code = 'MissingDependency';
    if ~nfx.internal.hasNativeReader()
        status.message = 'Run buildNativeReader or select Backend="matlab".';
        return
    end
    try
        if ~strcmp(nfx.internal.readerMex('info'), 'nfx-reader/1')
            status.message = 'Run buildNativeReader to update the native reader.';
            return
        end
        [pixels, status.code, status.message, status.offset] = ...
            nfx.internal.readerMex(operation, varargin{:});
        ok = strcmp(status.code, 'OK');
    catch exception
        if contains(exception.identifier, 'nomem', IgnoreCase=true) || ...
                contains(exception.identifier, 'sizeLimit', IgnoreCase=true)
            status.code = 'ResourceLimit';
        elseif ~any(strcmp(exception.identifier, ...
                {'MATLAB:invalidMEXFile', 'MATLAB:UndefinedFunction'}))
            status.code = 'MalformedFile';
        end
        status.message = ['Native image read failed. ' exception.message];
    end
end
