function published = publishCollection(files, paths, order, options, deferred, check)
    %publishCollection - Stage deferred input before replacing any source
    % Filesystem exception reporting is a MATLAB host operation. Publication
    % remains per file, with the manifest last and precise partial results.
    published = cell(1, numel(order)); count = 0;
    args = namedargs2cell(rmfield(options, 'Overwrite'));
    try
        if deferred
            % A later member may reference the same source as an earlier
            % destination. Consume every source before the first rename.
            stages = cell(size(paths));
            for k = order
                stages{k} = [tempname(fileparts(paths{k})) '.nfx-stage'];
            end
            cleanup = onCleanup(@() discard(stages));
            for k = order
                files(k).file.write(stages{k}, args{:});
            end
            for k = order
                check(files(k).file);
            end
        end
        for k = order
            if deferred
                publishTemporary(stages{k}, paths{k}, options.Overwrite);
            else
                files(k).file.write(paths{k}, args{:}, Overwrite=options.Overwrite);
            end
            count = count + 1; published{count} = paths{k};
        end
    catch exception
        if strcmp(exception.identifier, 'nfx:MemoryUsage'), rethrow(exception); end
        error('nfx:CollectionWrite', ...
            'Failed to publish %s. Already published (%d): %s. Cause: %s', ...
            paths{k}, count, strjoin(published(1:count), '; '), exception.message);
    end
end

function discard(stages)
    for k = 1:numel(stages)
        if isfile(stages{k}), delete(stages{k}); end
    end
end
