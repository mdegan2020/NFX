function [pixels, ok, status] = nativeRead(operation, varargin)
    %nativeRead - Call a matching optional gateway, with no fallback on error
    pixels = zeros(0, 0, 'uint8');
    ok = false;
    status = nfx.internal.readStatus();
    status.scope = 'image';
    status.offset = 0;
    status.code = 'MissingDependency';
    if ~nfx.internal.hasNativeReader()
        status.message = 'Run buildNativeReader to install or update the native reader.';
        return
    end
    try
        [pixels, status.code, status.message, status.offset, status.index] = ...
            nfx.internal.readerMex(operation, varargin{:});
        ok = strcmp(status.code, 'OK');
    catch exception
        if nfx.internal.isAllocationFailure(exception)
            status.code = 'ResourceLimit';
        elseif ~any(strcmp(exception.identifier, ...
                {'MATLAB:invalidMEXFile', 'MATLAB:mex:ErrInvalidMEXFile', ...
                 'MATLAB:UndefinedFunction'}))
            status.code = 'MalformedFile';
        end
        status.message = ['Native image read failed. ' exception.message];
    end
end
