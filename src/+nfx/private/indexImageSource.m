function [directory, status] = indexImageSource(fid, source, budget, threshold)
    %indexImageSource - Inspect compressed addressing without invoking a codec
    directory = nfx.internal.emptyImageDirectory();
    status = nfx.internal.readStatus(); status.offset = 0;
    entry = source.entry; l = entry.layout;
    if (isfield(source, 'directory') && source.directory.ready) || strcmp(l.ic, 'NC')
        % The caller still checks the source on an idempotent request.
        return
    end
    total = entry.location.dataLength;
    get = @(offset, n) nfx.internal.readRange(fid, entry.location.dataOffset + offset, n);
    if nfx.internal.isLosslessJPEG(l.ic)
        info = nfx.internal.jpegLayout(entry);
        [directory, ~, status] = jpegRegionPlan(get, entry, info, ...
            min(budget, total), threshold, 0, []);
        return
    end
    [profile, valid, status] = readJPEG2000Profile(entry, source.j2klra, total);
    status.offset = 0;
    if ~valid, return; end
    dims = [l.nrows l.ncols l.bands];
    if min(dims(1:2)) < 32 || prod(ceil(dims(1:2) / 1024)) > 65535
        status.code = 'MalformedFile'; status.message = 'Invalid JPEG2000 image size or tile count.';
        return
    end
    try
        spec = struct('profile', profile, 'dimensions', dims, 'precision', l.nbpp, ...
            'total', total, 'threshold', threshold);
        directory = waveletDirectory(get, spec, budget);
        directory.cost = directory.cost + 2;
        if directory.cost > budget
            status.code = 'ResourceLimit'; status.message = 'JPEG2000 index exceeds MaxBytes.';
            return
        end
        if ~isequal(get(total - 2, 2), uint8([255 217]))
            status.offset = total - 2; status.code = 'MalformedFile';
            status.message = 'Missing JPEG2000 EOC.';
        end
    catch ex
        if any(strcmp(ex.identifier, {'nfx:ReadSeek', 'nfx:ReadShort', 'nfx:MemoryUsage'}))
            rethrow(ex)
        elseif strcmp(ex.identifier, 'nfx:RegionBudget') || nfx.internal.isAllocationFailure(ex)
            status.code = 'ResourceLimit';
        else
            status.code = 'MalformedFile';
        end
        status.message = ex.message;
    end
end
