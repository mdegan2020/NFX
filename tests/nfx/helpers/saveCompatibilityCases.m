function saveCompatibilityCases(folder, format)
    %saveCompatibilityCases - Create trusted local MAT inputs with the active NFX
    %   Run against the producer's src, with the current test helpers on the
    %   path. Keep deferred objects beside their original, unchanged sources.
    arguments
        folder {mustBeTextScalar}
        format {mustBeMember(format, {'-v7', '-v7.3'})} = '-v7'
    end
    [base, first] = fixtureFile();
    first.header.icom = ["first"; "second"];
    [~, next] = fixtureFile(uint8([0 127; 255 1]));
    sensor = fixtureSensor();
    sensor.time_stamped_data = [ ...
        nfx.SENSRB.timeSeries('10a', [1 2], [10 20]), ...
        nfx.SENSRB.timeSeries('10b', 3, 30), ...
        nfx.SENSRB.timeSeries('10a', 1:5000, 101:5100)];
    sensor.uncertainty_data = nfx.SENSRB.uncertainty('12d3.2', 0.1, '12d2.1');
    records = sensor.physicalRecords();
    [decoded, ok, s] = nfx.SENSRB.deserializeRecords(records);
    assert(ok, s.message);
    assembled = nfx.File(header=base.header) + (first + sensor) + next + fixtureText();
    assembled.write(fullfile(folder, 'images.ntf'));
    putBytes(fullfile(folder, 'c5.ntf'), literalJPEG());
    putBytes(fullfile(folder, 'm5.ntf'), literalMaskedJPEG());
    files = {'images.ntf', 'c5.ntf', 'm5.ntf'};
    for k = 1:numel(files)
        source = fullfile(folder, files{k});
        [pending, ok, s] = nfx.File.read(source, Backend='matlab', IndexImages=true);
        assert(ok, s.message);
        [loaded, ok, s] = pending.readAll();
        assert(ok, s.message);
        inputs(k) = struct('name', files{k}, 'pending', pending, 'loaded', loaded); %#ok<AGROW>
    end
    originals = fullfile(folder, 'members');
    mkdir(originals);
    paths = fixtureMIECollection().write(originals);
    [collection, ok, s] = nfx.MIECollection.read(paths{end}, readAll=false);
    assert(ok, s.message);
    [eager, ok, s] = nfx.MIECollection.read(paths{end}, readAll=true);
    assert(ok, s.message);
    producer = version;
    save(fullfile(folder, 'nfx.mat'), 'inputs', 'decoded', 'records', ...
        'paths', 'collection', 'eager', 'producer', format);
end
