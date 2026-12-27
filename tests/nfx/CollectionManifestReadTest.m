classdef CollectionManifestReadTest < NfxTest
    methods (Test)
        function shortManifestListRetainsOriginalGroups(t)
            source = fixtureMIECollection();
            paths = source.write(t.folder);
            % Put only the manifest line in FILE001. Both lists fit in
            % one segment, but the producer marked each list separately.
            path = paths{end};
            raw = readBytes(path);
            [index, ok] = nfx.internal.indexNITF(raw);
            t.assertTrue(ok);
            loc = index.texts.location;
            header = raw(loc.headerOffset + 1:loc.dataOffset);
            header(108:109) = uint8('US');
            header(121) = uint8('1');
            other = header;
            other(9) = uint8('2');
            other(121) = uint8('2');
            data = raw(loc.dataOffset + (1:loc.dataLength));
            split = find(data == 10, 1);
            % No images, graphics or DESs in this test manifest.
            table = sprintf('002%04d%05d%04d%05d', numel(header), ...
                split, numel(other), numel(data) - split);
            raw = [raw(1:369) uint8(table) raw(382:loc.headerOffset) ...
                header data(1:split) other data(split + 1:end)];
            raw(343:360) = uint8(sprintf('%012d%06d', numel(raw), index.hl + 9));
            putBytes(path, raw);
            [copy, ok, s] = nfx.MIECollection.read(path, readAll=false);
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.metadata_complete);
            dest = fullfile(t.folder, 'split'); mkdir(dest);
            names = copy.write(dest, PassThrough=true);
            t.verifyEqual(readBytes(names{end}), raw);
            copy.base_name = 'renamed';
            plan = copy.plan();
            lists = plan(1).file.texts;
            t.assertNumElements(lists, 2);
            t.verifyEqual(lists(1).data, [plan(1).filename char([13 10])]);
            t.verifyEqual(lists(1).header.tsctlh, '1');
            t.verifyEqual(lists(2).header.tsctlh, '2');
        end

        function splitFilenameListsReadEveryNamedMember(t)
            collection = longCollection();
            folder = t.folder;
            paths = collection.write(folder);
            [manifest, ok, status] = nfx.File.read(paths{end}, readAll=true);
            t.assertTrue(ok, status.message); t.assertNumElements(manifest.texts, 2);
            t.verifyEqual(manifest.texts(2).header.textid, 'FILE002');
            bytes = readBytes(paths{end});
            [index, ok] = nfx.internal.indexNITF(bytes);
            t.assertTrue(ok);
            for k = 1:2
                at = index.texts(k).location.headerOffset;
                bytes(at + (108:109)) = uint8('US');
                bytes(at + 121) = uint8('0') + uint8(k);
            end
            putBytes(paths{end}, bytes);
            [copy, ok, status] = nfx.MIECollection.read(paths{end});
            t.assertTrue(ok, status.message); t.verifyNumElements(copy.blocks, 650);
            planned = copy.plan();
            t.verifyEqual(planned(end).filename, [collection.base_name '.i650.ntf']);
            t.verifyEqual(planned(end).file.images.data, uint8(197));
            t.verifyFalse(status.metadata_complete);
            t.verifyEqual(planned(1).file.texts(1).header.tsctlh, '1');
            t.verifyEqual(planned(1).file.texts(2).header.tsctlh, '2');
            % Moving entries across the FILE boundary would change codes.
            copy.base_name = repmat('n', 1, 151);
            report = copy.validate();
            t.verifyFalse(report.valid);
            t.verifyTrue(any(strcmp({report.issues.id}, 'ManifestMarkings')));
            delete(paths{end - 1});
            [copy, ok, status] = nfx.MIECollection.read(paths{end});
            t.verifyFalse(ok); t.verifyEqual(status.code, 'MissingFile');
            t.verifyEqual(status.path, paths{end - 1}); t.verifyEmpty(copy.blocks);
        end
    end
end

function collection = longCollection()
    collection = fixtureMIECollection(); collection.base_name = repmat('b', 1, 150);
    collection.layers = collection.layers(1);
    camera = collection.camera_sets.camera_sets(1).cameras(1);
    camera.nrows = 1; camera.ncols = 1;
    collection.camera_sets.camera_sets = struct('cameras', camera);
    collection.camera_ids.cameras = collection.camera_ids.cameras(1);
    block = collection.blocks(1); block.image.data = uint8(197);
    block.image.header.irep = 'MONO';
    block.image.header.nppbh = 1; block.image.header.nppbv = 1;
    block.timing.dt = zeros(1, 0, 'uint64');
    count = 650; collection.blocks = repmat(block, 1, count);
    windows = repmat(collection.intervals.intervals(1), 1, count);
    base = datetime(2026, 9, 15, 12, 0, 0, 'Format', 'yyyyMMddHHmmss');
    for k = 1:count
        prefix = char(base + seconds(k - 1)); finish = char(base + seconds(k));
        windows(k) = struct('time_interval_index', k, ...
            'start_timestamp', [prefix '.000000000'], ...
            'end_timestamp', [finish '.000000000']);
        collection.blocks(k).timing.time_interval_index = k;
        collection.blocks(k).timing.base_timestamp = windows(k).start_timestamp;
        collection.blocks(k).start_timestamp = windows(k).start_timestamp;
        collection.blocks(k).end_timestamp = [prefix '.250000000'];
    end
    collection.intervals = nfx.TMINTA(windows);
end
