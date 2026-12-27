function [file, ok, status, encoded] = readFile(filename, options)
    %readFile - Validate host options, load bounded bytes, and restore a File
    encoded = 0;
    maxBytes = options.MaxBytes; maxPixels = options.MaxPixels;
    readAll = options.readAll; selected = options.readSegment;
    memoryWarningBytes = options.MemoryWarningBytes;
    [decoder, validDecoder] = nfx.internal.readerOptions(options);
    file = nfx.File(); ok = false; status = nfx.internal.readStatus();
    validName = (ischar(filename) && isrow(filename)) || ...
        (isstring(filename) && isscalar(filename) && ~ismissing(filename));
    if ~validName || strlength(filename) == 0 || any(char(filename) == 0) || ...
            ~nfx.internal.validReadLimit(maxBytes) || ...
            ~nfx.internal.validReadLimit(maxPixels) || ...
            ~nfx.internal.validMemoryWarning(memoryWarningBytes) || ...
            ~validDecoder || ...
            ~islogical(options.IndexImages) || ~isscalar(options.IndexImages) || ...
            ~islogical(readAll) || ~isscalar(readAll) || ...
            ~nfx.internal.validImageSelection(selected) || ...
            (readAll && ~isempty(selected))
        status.code = 'InvalidInput';
        status.message = ['Supply a filename, positive limits, logical readAll and IndexImages, ' ...
            'a nonnegative MemoryWarningBytes (Inf allowed), and distinct ' ...
            'image indices and valid decoder options. Use either readAll or readSegment.'];
        return
    end
    filename = char(filename);
    [data, identity, ok, status] = nfx.internal.loadMetadata(filename, maxBytes, memoryWarningBytes);
    status.path = filename;
    if ~ok, return; end
    [file, ok, status] = nfx.internal.FileReader.readMetadata( ...
        data, identity, maxPixels, maxBytes, memoryWarningBytes, decoder);
    if ~ok, file = nfx.File(); status.path = filename; return; end
    if readAll, selected = 1:numel(file.images); end
    encoded = numel(data.bytes);
    if ~isempty(selected)
        if any(selected > numel(file.images))
            ok = false; status.code = 'InvalidInput';
            status.message = 'Select existing one-based image segment indices.';
        else
            for k = selected, encoded = encoded + file.images(k).li; end
            if encoded > maxBytes
                ok = false; status.code = 'ResourceLimit';
                status.message = sprintf('Selected content requires %.0f bytes; MaxBytes is %.0f.', ...
                    encoded, maxBytes);
            else
                [file, ok, status] = file.readSegment(selected, ...
                    MaxPixels=maxPixels, MaxBytes=maxBytes, ...
                    MemoryWarningBytes=memoryWarningBytes);
            end
        end
    end
    status.path = filename;
    if ~ok, file = nfx.File(); end
end
