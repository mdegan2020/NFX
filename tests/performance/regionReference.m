function ref = regionReference(source, file, bounds, folder)
    % Establish the reference using complete, hash-checked decoded samples.
    k = bounds(1);
    assert(k >= 1 && k <= numel(source.hashes) && ...
        all(bounds(2:5) > 0) && bounds(2) <= bounds(3) && bounds(4) <= bounds(5) && ...
        all(bounds([3 5]) <= source.shape(k,1:2)) && bounds(6) <= 5 && ...
        (bounds(6) == 0 || ismember(source.profiles{k}, {'NPJE', 'EPJE'})), ...
        'benchmark:Bounds', 'Invalid region or resolution for the selected image.');
    ref.image = file.images(k);
    [loaded, ok, s] = ref.image.read(Backend="matlab");
    assert(ok, ...
        'benchmark:Pixels', 'Full reference failed for segment %d. %s', k, s.message);
    ReaderPerformanceTest.checkImage(source, loaded, k);
    data = loaded.data;
    if bounds(6) > 0
        stored = fullfile(folder, 'reference.j2k');
        putBytes(stored, loaded.compression.codestream);
        data = imread(stored, ReductionLevel=bounds(6));
    end
    rect = ceil(bounds(2:5) / 2^bounds(6));
    expected = data(rect(1):rect(2), rect(3):rect(4), :, :);
    ref.hash = readerDigest(expected);
    ref.shape = size(expected, 1:4);
end
