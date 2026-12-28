function exportMatlabReference(dataFolder, destination, corpusFolder)
%exportMatlabReference Capture public MATLAB SENSRB fields for JS comparison.
%   Run in an isolated MATLAB with just the desired revision's src on its
%   path. Run node web/tests/export.js first. Output stays in ignored data.
    arguments
        dataFolder (1, 1) string
        destination (1, 1) string
        corpusFolder (1, 1) string = ""
    end
    names = ["minimal", "complete", "split", "remapped", "unknown", ...
        "spelling", "zero", "orphan", "mismatch"];
    extra = jsondecode(fileread(fullfile(dataFolder, 'parity.json')));
    names = [names reshape(string(extra), 1, [])];
    result = struct();
    for name = names
        meta = jsondecode(fileread(fullfile(dataFolder, name + ".json")));
        records = repmat(struct('tag', 'SENSRB', 'payload', uint8([])), ...
            1, numel(meta.payloads));
        for k = 1:numel(records)
            records(k).payload = bytes(fullfile(dataFolder, meta.payloads{k}));
        end
        [sensor, ok, status] = nfx.SENSRB.deserializeRecords(records);
        item = struct('ok', ok, 'code', status.code);
        if ok
            [item.sensor, item.unknowns] = publicFields(sensor, numel(records));
            item.replayed = isequal(sensor.physicalRecords(), records);
        end
        result.(name) = item;
    end
    for name = ["multiple", "overflow", "scanner"]
        [file, ok, status] = nfx.File.read(fullfile(dataFolder, name + ".ntf"));
        item = struct('ok', ok, 'code', status.code);
        if ok
            item.counts = arrayfun(@(im) im.treCount('SENSRB'), file.images);
            for k = 1:numel(file.images)
                for j = 1:item.counts(k)
                    [sensor, found, why] = file.images(k).SENSRB(j);
                    assert(found, why.message);
                    count = numel(sensor.physicalRecords());
                    [out, fills] = publicFields(sensor, count);
                    key = sprintf('s%d_a%d', k, j);
                    item.(key) = struct('sensor', out, 'unknowns', {fills}, ...
                        'records', count);
                end
            end
        end
        result.(name) = item;
    end
    if strlength(corpusFolder)
        names = ["simulated-pushbroom", "five-whiskbroom", ...
            "latitude-signed-fixed", "latitude-signed-padded", ...
            "minimal-standard-split", "minimal-early-split", ...
            "alternate-boundary", "split-2500", "split-99900"];
        for name = names
            item = referenceFile(fullfile(corpusFolder, name + ".ntf"));
            result.corpus.(replace(name, "-", "_")) = item;
        end
    end
    fid = fopen(destination, 'w');
    assert(fid >= 0, 'Cannot open reference output.');
    close = onCleanup(@() fclose(fid));
    fprintf(fid, '%s\n', jsonencode(result));
end

function item = referenceFile(filename)
    [file, ok, status] = nfx.File.read(filename, Backend='matlab');
    item = struct('ok', ok, 'code', status.code);
    if ~ok, return; end
    image = file.images(1);
    assert(image.treCount('SENSRB') == 1);
    [sensor, ok, status] = image.SENSRB();
    item = struct('ok', ok, 'code', status.code);
    if ok
        count = nnz(strcmp({image.tre_records.tag}, 'SENSRB'));
        [item.sensor, item.unknowns] = publicFields(sensor, count);
        item.records = count;
    end
end

function value = bytes(path)
    fid = fopen(path, 'rb');
    assert(fid >= 0, 'Cannot open fixture input.');
    close = onCleanup(@() fclose(fid));
    value = fread(fid, Inf, '*uint8').';
end

function [out, unknowns] = publicFields(sensor, count)
    out = struct();
    unknowns = {};
    fields = properties(sensor);
    for k = 1:numel(fields)
        field = fields{k};
        if strcmp(field, 'cel') && count > 1
            value = NaN;
        else
            value = sensor.(field);
        end
        if isscalar(value) && isnumeric(value) && isnan(value) && ~strcmp(field, 'cel')
            unknowns{end + 1} = ['/' field]; %#ok<AGROW>
        end
        if isnumeric(value) && isempty(value) && ~strcmp(field, 'transform_param')
            value = NaN;
        end
        out.(field) = value;
    end
    for k = 1:numel(sensor.point_data)
        point = sensor.point_data(k);
        for field = ["p_latitude", "p_longitude", "p_elevation", "p_range"]
            for j = find(isnan(point.(field)))
                unknowns{end + 1} = sprintf('/point_data/%d/%s/%d', ...
                    k - 1, field, j - 1); %#ok<AGROW>
            end
        end
    end
end
