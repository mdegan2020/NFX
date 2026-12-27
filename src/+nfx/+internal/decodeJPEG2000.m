function [pixels, ok, status] = decodeJPEG2000(data, backend, threads, maxPixels, area, precision)
    %decodeJPEG2000 - Isolate MATLAB codec and temporary-file host services
    if nargin < 2, backend = 'auto'; end
    if nargin < 3, threads = 4; end
    if nargin < 4, maxPixels = flintmax; end
    if nargin < 5, area = []; end
    if nargin < 6, precision = 8; end
    pixels = zeros(0, 0, 'uint8'); ok = false;
    status = nfx.internal.readStatus(); status.scope = 'image';
    if ~nfx.internal.validJPEG2000Options(backend, threads) || ...
            ~nfx.internal.validReadLimit(maxPixels)
        status.code = 'InvalidInput';
        status.message = 'Invalid JPEG2000 backend, Threads, or MaxPixels.';
        return
    end
    backend = nfx.internal.waveletBackend(backend, ~isempty(area), precision);
    if strcmp(backend, 'unavailable')
        status.code = 'MissingDependency';
        status.message = 'Rebuild the requested MEX for 9 through 15 bit JPEG2000 samples.';
        return
    end
    if strcmp(backend, 'native')
        if isempty(area)
            [pixels, ok, status] = nfx.internal.nativeRead('j2k', data, maxPixels, threads);
        else
            [pixels, ok, status] = nfx.internal.nativeRead('j2k', data, maxPixels, threads, area);
        end
        return
    end
    if strcmp(backend, 'mex')
        try
            nfx.internal.requireOpenJPEGMex();
            if isempty(area)
                pixels = nfx.internal.openjpegMex('decode', data, maxPixels, threads);
            elseif nfx.internal.hasOpenJPEGRegions()
                pixels = nfx.internal.openjpegMex('region', data, maxPixels, threads, area);
            else
                status.code = 'MissingDependency';
                status.message = 'Run buildOpenJPEGMex to enable JPEG2000 regions.';
                return
            end
            ok = true;
        catch exception
            status.code = 'MalformedFile';
            if any(strcmp(exception.identifier, {'nfx:OpenJPEGMexMissing', ...
                    'nfx:OpenJPEGMexVersion', 'MATLAB:invalidMEXFile', ...
                    'MATLAB:mex:ErrInvalidMEXFile', 'MATLAB:UndefinedFunction'}))
                status.code = 'MissingDependency';
            elseif strcmp(exception.identifier, 'nfx:OpenJPEGResourceLimit') || ...
                    nfx.internal.isAllocationFailure(exception)
                status.code = 'ResourceLimit';
            end
            status.message = ['JPEG2000 MEX decode failed: ' exception.message];
        end
        return
    end
    if exist('imread', 'file') == 0 && exist('imread', 'builtin') == 0
        status.code = 'MissingDependency';
        status.message = 'The MATLAB imread JPEG2000 decoder is unavailable.';
        return
    end
    stage = 'IOError';
    try
        filename = [tempname '.j2c'];
        removeTemporary = onCleanup(@() removeFile(filename));
        [fid, message] = fopen(filename, 'wb');
        if fid < 0
            status.code = stage; status.message = message; return
        end
        closeTemporary = onCleanup(@() fclose(fid));
        count = fwrite(fid, data, 'uint8');
        [message, errorNumber] = ferror(fid);
        if count ~= numel(data) || errorNumber ~= 0
            status.code = stage;
            status.message = ['Cannot stage JPEG2000 bytes. ' message];
            clear closeTemporary
            clear removeTemporary
            return
        end
        clear closeTemporary
        stage = 'MalformedFile';
        warningID = 'MATLAB:imagesci:jp2adapter:libraryWarning';
        previousWarning = warning('query', warningID);
        restoreWarning = onCleanup(@() warning(previousWarning));
        warning('error', warningID);
        if isempty(area)
            pixels = imread(filename);
        else
            pixels = imread(filename, 'ReductionLevel', area(5), ...
                'PixelRegion', {area(1:2), area(3:4)});
        end
        clear restoreWarning
        clear removeTemporary
        ok = true;
    catch exception
        clear closeTemporary
        clear removeTemporary
        pixels = zeros(0, 0, 'uint8'); status.code = stage;
        if contains(lower(exception.identifier), 'license') || ...
                strcmp(exception.identifier, 'MATLAB:UndefinedFunction')
            status.code = 'MissingDependency';
        elseif nfx.internal.isAllocationFailure(exception)
            status.code = 'ResourceLimit';
        end
        status.message = ['JPEG2000 decode failed: ' exception.message];
    end
end

function removeFile(filename)
    %removeFile - Clean up only the temporary file owned by this adapter
    if isfile(filename), delete(filename); end
end
