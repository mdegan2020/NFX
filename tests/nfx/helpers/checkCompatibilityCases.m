function checkCompatibilityCases(folder, output)
    %checkCompatibilityCases - Verify saved values with the current consumer
    %   Use only MAT files created locally by saveCompatibilityCases.
    state = load(fullfile(folder, 'nfx.mat'));
    assert(isa(state.decoded, 'nfx.SENSRB'));
    assert(numel(state.records) > 1 && isequal(state.decoded.physicalRecords(), state.records));
    ref = state.decoded.uncertainty_data;
    assert(strcmp(ref.uncertainty_first_type, '12d1.4'));
    assert(isequal(state.decoded.time_stamped_data(1).time_stamp_time, [1 2 1:5000]));
    assert(numel(state.inputs) == 3);
    [~, c5] = literalJPEG();
    [~, m5, ~, pads] = literalMaskedJPEG();
    pixels = {reshape(uint16(257:291), 5, 7), c5, m5};
    for k = 1:numel(state.inputs)
        entry = state.inputs(k);
        source = fullfile(folder, entry.name);
        original = readBytes(source);
        assert(isa(entry.pending, 'nfx.File') && isa(entry.loaded, 'nfx.File'));
        assert(all([entry.pending.images.isIndexed]) && ~any([entry.pending.images.pixelsLoaded]));
        assert(all([entry.loaded.images.pixelsLoaded]));
        assert(isequal(entry.pending.images(1).readRegion(), pixels{k}));
        assert(isequal(entry.loaded.images(1).data, pixels{k}));
        [loaded, ok, s] = entry.pending.readAll();
        assert(ok, s.message);
        assert(isequal(loaded.images(1).data, pixels{k}));
        for mode = {'pending', 'loaded'}
            dest = fullfile(output, [mode{1} '-' entry.name]);
            entry.(mode{1}).write(dest);
            assert(isequal(readBytes(dest), original));
        end
    end
    assert(isequal(state.inputs(3).loaded.images.padMask(), pads));
    file = state.inputs(1).loaded;
    assert(isequal(file.images(2).data, uint8([0 127; 255 1])));
    assert(isequal([file.images(1).header.nicom file.images(2).header.nicom], [2 0]));
    assert(isequal(file.images(1).SENSRB().physicalRecords(), state.records));
    assert(isequal(file.images(1).RPC00B().payload(), fixtureRPC().payload()));
    assert(~state.collection.pixelsLoaded && state.eager.pixelsLoaded);
    for name = {'collection', 'eager'}
        value = state.(name{1});
        assert(value.validate().valid);
        dest = fullfile(output, name{1});
        mkdir(dest);
        copied = value.write(dest);
        assert(numel(copied) == numel(state.paths));
        for k = 1:numel(copied)
            assert(isequal(readBytes(copied{k}), readBytes(state.paths{k})));
        end
    end
end
