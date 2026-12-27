function [bytes, ok, status] = loadImageSource(source, maxBytes, select)
    %loadImageSource - Read one deferred payload after checking its source
    bytes = zeros(1, 0, 'uint8'); ok = false;
    status = nfx.internal.readStatus(); status.path = source.path;
    status.scope = 'image'; status.index = source.index;
    status.offset = source.entry.location.dataOffset;
    if nargin < 3 && source.entry.location.dataLength > maxBytes
        status.code = 'ResourceLimit';
        status.message = 'The selected image payload exceeds MaxBytes.'; return
    end
    try
        info = dir(source.path);
        if isempty(info)
            status.code = 'IOError';
            status.message = 'The deferred image source is no longer available.'; return
        end
        if info.bytes ~= source.length || info.datenum ~= source.modified
            status.code = 'SourceChanged';
            status.message = 'The deferred image source has changed; read the file again.';
            return
        end
        [fid, message] = fopen(source.path, 'rb');
        if fid < 0
            status.code = 'IOError'; status.message = message; return
        end
        cleanup = onCleanup(@() fclose(fid));
        fileHeader = nfx.internal.readRange(fid, 0, numel(source.fileHeader));
        imageHeader = nfx.internal.readRange(fid, source.entry.location.headerOffset, ...
            numel(source.imageHeader));
        if ~isequal(fileHeader, source.fileHeader) || ...
                ~isequal(imageHeader, source.imageHeader)
            status.code = 'SourceChanged';
            status.message = 'The deferred source headers have changed.'; return
        end
        % Recheck identity even if a truncated block or a codec failure
        % interrupted the read. A changed source takes precedence.
        child = nfx.internal.readStatus();
        try
            if nargin < 3
                bytes = nfx.internal.readRange(fid, source.entry.location.dataOffset, ...
                    source.entry.location.dataLength);
            else
                % An optional host reader seeks to selected blocks or tile-parts.
                % Its offsets are relative to the image payload.
                [bytes, child] = select(fid);
            end
        catch exception
            if ~any(strcmp(exception.identifier, {'nfx:ReadShort', 'nfx:ReadSeek'}))
                rethrow(exception)
            end
            child.code = 'IOError'; child.message = exception.message;
        end
        after = dir(source.path);
        if isempty(after) || after.bytes ~= source.length || ...
                after.datenum ~= source.modified
            bytes = zeros(1, 0, 'uint8'); status.code = 'SourceChanged';
            status.message = 'The deferred image source changed while reading.'; return
        end
        if ~strcmp(child.code, 'OK')
            bytes = zeros(1, 0, 'uint8');
            status.code = child.code; status.message = child.message;
            if isfinite(child.offset), status.offset = status.offset + child.offset; end
            return
        end
        ok = true;
        clear cleanup
    catch exception
        bytes = zeros(1, 0, 'uint8');
        if any(strcmp(exception.identifier, {'nfx:MemoryUsage', 'nfx:WriteFailed'}))
            rethrow(exception)
        end
        status.code = 'IOError';
        if nfx.internal.isAllocationFailure(exception)
            status.code = 'ResourceLimit';
        end
        status.message = exception.message;
    end
end
