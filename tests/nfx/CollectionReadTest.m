classdef CollectionReadTest < NfxTest
    properties (TestParameter)
        variation = {'ordinary', 'manifestMappings', 'unavailable', ...
            'allUnavailable', 'metadataOnly', 'quicklook', 'interleaved', 'templates'}
        contextSource = {'manifest', 'imagery'}
        largeField = {'delta', 'multiplier'}
        invalidSource = {42, [], '', "", missing, {42}, {''}, ['a'; 'b'], char(0)}
        invalidLimit = {0, -1, 1.5, Inf, NaN, single(1), [1 2], 1i}
        damage = {'definitions', 'mapping', 'timing', 'listID', 'listPath', ...
            'listDuplicate', 'listMissing', 'layer', 'filename'}
    end
    methods (Test)
        function deferredVariantsNeedNoDecoder(t, variation)
            source = readerCollection(variation);
            paths = source.write(t.folder);
            [c, ok, s] = nfx.MIECollection.read(paths{end}, readAll=false, MaxPixels=1);
            t.assertTrue(ok, s.message);
            available = find([c.blocks.available]);
            empty = isempty(available) && isempty(c.quicklooks);
            t.verifyEqual(s.pixels_complete, empty);
            t.verifyEqual(c.pixelsLoaded, empty);
            t.verifyTrue(s.context_complete);
            t.verifyTrue(s.metadata_complete);
            report = c.validate();
            t.verifyTrue(report.valid); t.verifyEqual(report.complete, empty);
            plan = c.plan();
            for k = 1:numel(plan)
                t.verifyFalse(any([plan(k).file.images.pixelsLoaded]));
            end
            if ~isempty(available)
                [same, ok, s] = c.readBlock(available(1));
                t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
                t.verifyFalse(same.blocks(available(1)).image.pixelsLoaded);
            end
            if ~isempty(c.quicklooks)
                [~, ok, s] = c.quicklooks.read();
                t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            end
            output = fullfile(t.folder, 'copy'); mkdir(output);
            published = c.write(output, PassThrough=true);
            t.verifyNumElements(published, numel(paths));
            for k = 1:numel(paths)
                t.verifyEqual(readBytes(published{k}), readBytes(paths{k}));
            end
        end

        function markedCatalogUsesCorrectOccurrence(t)
            source = fixtureMIECollection();
            first = source.layers(1).bytes();
            second = source.layers(2).bytes();
            % Only the second MIMCSA and later records should overflow.
            free = nfx.FREESA(99985 - 11 - numel(first));
            source.manifest_template = nfx.File(header=source.header) + free;
            paths = source.write(t.folder);
            raw = readBytes(paths{end});
            [index, ok] = nfx.internal.indexNITF(raw);
            t.assertTrue(ok);
            at = index.des.location.headerOffset;
            raw(at + (31:32)) = uint8('US');
            raw(at + 44) = uint8('1');
            putBytes(paths{end}, raw);
            [copy, ok, s] = nfx.MIECollection.read(paths{end});
            t.assertTrue(ok, s.message);
            copy.manifest_template = copy.manifest_template.removeTRE(1);
            planned = copy.plan();
            manifest = planned(1).file;
            t.assertNumElements(manifest.des, 1);
            t.verifyEqual(manifest.des.header.desctlh, '1');
            t.verifyEqual(manifest.des.data(1:numel(second)), second);
            header = manifest.header.bytes();
            t.verifyEqual(header(end - numel(first) + 1:end), first);
        end

        function legacySlotCannotReplaceKnownOwnerLayout(t)
            % Legacy saved collections kept layout hints on each slot.
            records = struct('tag', 'FREESA', 'payload', uint8(255), 'id', 1);
            codes = struct('clsy', 'US', 'ctlh', '1');
            owner = nfx.internal.TREStore.fromSnapshots(records, [0 0 0], codes);
            slot = struct('records', records, 'packing', [1 0 0]);
            owner = owner.restoreLayout(slot);
            [inline, excess] = owner.areas(99985);
            t.verifyEmpty(inline);
            t.verifyEqual(excess, [uint8('FREESA00001') uint8(255)]);
            t.verifyEqual(owner.overflowMarkings, codes);
            % A pre-M11 object with no owner layout still uses its hint.
            legacy = nfx.internal.TREStore.fromSnapshots(records);
            slot.packing = [0 0 0];
            legacy = legacy.restoreLayout(slot);
            [inline, excess] = legacy.areas(99985);
            t.verifyEmpty(inline);
            t.verifyEqual(excess, [uint8('FREESA00001') uint8(255)]);
        end

        function markedOverflowFollowsMotionBlocksAndQuicklooks(t)
            source = readerCollection('quicklook');
            source.blocks(1).image = source.blocks(1).image + nfx.FREESA(99985);
            source.quicklooks = source.quicklooks + nfx.FREESA(99985);
            paths = source.write(t.folder);
            % Shrink a producer's overflow until the records could fit
            % inline. Its code still belongs to the original records.
            for k = [1 numel(paths)]
                raw = readBytes(paths{k});
                [index, ok] = nfx.internal.indexNITF(raw);
                t.assertTrue(ok);
                loc = index.des.location;
                raw(loc.headerOffset + (31:32)) = uint8('US');
                raw(loc.headerOffset + 44) = uint8('0') + uint8(k);
                at = loc.dataOffset;
                t.assertEqual(char(raw(at + (1:11))), 'FREESA99985');
                raw(at + (7:11)) = uint8('00100');
                raw(at + 112:at + 99996) = [];
                raw(343:354) = uint8(sprintf('%012d', numel(raw)));
                ld = 379 + 16 * numel(index.images) + 9 * numel(index.texts);
                raw(ld + (1:9)) = uint8(sprintf('%09d', loc.dataLength - 99885));
                putBytes(paths{k}, raw);
            end
            [copy, ok, s] = nfx.MIECollection.read(paths{end}, readAll=false);
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.metadata_complete);
            dest = readerCollection('quicklook');
            dest.blocks(1).image = dest.blocks(1).image + nfx.FREESA(100);
            dest.quicklooks = dest.quicklooks + nfx.FREESA(100);
            folder = fullfile(t.folder, 'inline'); mkdir(folder);
            inlinePaths = dest.write(folder);
            [existing, ok, s] = nfx.MIECollection.read(inlinePaths{end});
            t.assertTrue(ok, s.message);
            for target = [dest existing]
                target.blocks(1) = copy.blocks(1);
                target.quicklooks = copy.quicklooks;
                planned = target.plan();
                t.verifyFalse(target.validate().complete);
                t.assertNumElements(planned(1).file.des, 1);
                t.assertNumElements(planned(2).file.des, 1);
                t.verifyEqual(planned(1).file.des.header.desctlh, '5');
                t.verifyEqual(planned(2).file.des.header.desctlh, '1');
                target.blocks(1).timing.reference_frame_num = 9;
                changed = target.plan();
                t.verifyEqual(changed(2).file.des.header.desctlh, '1');
                block = changed(2).file.images(1);
                t.verifyEqual(block.MTIMSA().reference_frame_num, 9);
                added = block + nfx.FREESA(5);
                edited = changed(2).file.replaceImage(1, added);
                t.verifyEqual(edited.des.header.desctlh, '1');
            end
        end

        function markedManifestAndOverflowSurviveRenaming(t)
            source = fixtureMIECollection();
            source.manifest_template = nfx.File(header=source.header) + ...
                fixtureText() + nfx.FREESA(99985);
            source.blocks(1).image = source.blocks(1).image + nfx.FREESA(99985);
            paths = source.write(t.folder);
            for k = [1 numel(paths)]
                raw = readBytes(paths{k});
                [index, ok] = nfx.internal.indexNITF(raw);
                t.assertTrue(ok);
                at = index.des(1).location.headerOffset;
                raw(at + (31:32)) = uint8('US');
                raw(at + 44) = uint8('1');
                if k == numel(paths)
                    at = index.texts(end).location.headerOffset;
                    raw(at + (108:109)) = uint8('US');
                    raw(at + 121) = uint8('2');
                end
                putBytes(paths{k}, raw);
            end
            [collection, ok, s] = nfx.MIECollection.read(paths{end}, readAll=false);
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.metadata_complete);
            folder = fullfile(t.folder, 'copy');
            mkdir(folder);
            same = collection.write(folder, PassThrough=true);
            for k = 1:numel(paths)
                t.verifyEqual(readBytes(same{k}), readBytes(paths{k}));
            end
            collection.base_name = 'changed';
            plan = collection.plan();
            t.verifyEqual(plan(1).file.des.header.desctlh, '1');
            t.verifyEqual(plan(2).file.des.header.desctlh, '1');
            t.verifyEmpty(plan(1).file.texts(1).header.tsclsy);
            t.verifyEqual(plan(1).file.texts(2).header.tsclsy, 'US');
            t.verifyEqual(plan(1).file.texts(2).header.tsctlh, '2');
            t.verifySubstring(plan(1).file.texts(2).data, 'changed.');
            renamed = collection.write(t.folder);
            [again, ok, s] = nfx.MIECollection.read(renamed{end});
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.metadata_complete);
            updated = again.plan();
            t.verifyEqual(updated(1).file.texts(2).header.tsctlh, '2');
        end

        function deferredAggregateBytesAndExplicitPaths(t)
            source = fixtureMIECollection(); paths = source.write(t.folder);
            bytes = 0;
            for k = 1:numel(paths)
                file = nfx.File.read(paths{k}); h = file.header;
                bytes = bytes + h.fl - sum(h.li);
            end
            [c, ok, s] = nfx.MIECollection.read(fliplr(paths), readAll=false, MaxBytes=bytes);
            t.assertTrue(ok, s.message);
            t.verifyFalse(c.pixelsLoaded);
            [~, ok, s] = nfx.MIECollection.read(paths{end}, readAll=false, MaxBytes=bytes-1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            [~, ok, s] = nfx.MIECollection.read(paths{end}, readAll=false, MaxFiles=numel(paths)-1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            [~, ok, s] = nfx.MIECollection.read(paths{end}, MaxBytes=bytes);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            for arg = {0, [], true(1, 2), "false"}
                [~, ok, s] = nfx.MIECollection.read(paths{end}, readAll=arg{1});
                t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
            end
            for k = 1:numel(c.blocks)
                [c, ok, s] = c.readBlock(k);
                t.assertTrue(ok, s.message);
                t.verifyEqual(s.pixels_complete, k == numel(c.blocks));
                t.verifyEqual(c.blocks(k).image.data, source.blocks(k).image.data);
                t.verifyEqual(c.blocks(k).image.treCount('MTIMSA'), 0);
            end
            t.verifyTrue(c.pixelsLoaded); t.verifyTrue(c.validate().complete);
            for k = {0, -1, [1 2], NaN, 8, '1'}
                [~, ok, s] = c.readBlock(k{1});
                t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
            end
        end

        function blockTimingAndStrictValidation(t)
            source = readerCollection('unavailable');
            paths = source.write(t.folder);
            [c, ok, s] = nfx.MIECollection.read(paths{end}, readAll=false);
            t.assertTrue(ok, s.message);
            absent = find(~[c.blocks.available], 1);
            [~, ok, s] = c.readBlock(absent);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
            k = find([c.blocks.available], 1);
            im = c.blocks(k).image;
            t.verifyEqual(im.data, source.blocks(2).image.data);
            t.verifyFalse(im.pixelsLoaded);
            t.verifyFalse(im.validate().valid);
            alone = nfx.File(header=c.header) + im;
            t.verifyError(@() alone.write(fullfile(t.folder, 'untimed.ntf')), 'nfx:Invalid');
            [partial, ok, s] = c.readBlock(k);
            t.assertTrue(ok, s.message);
            t.verifyTrue(partial.blocks(k).image.pixelsLoaded);
            t.verifyFalse(c.blocks(k).image.pixelsLoaded);
            t.verifyFalse(partial.pixelsLoaded);
            dest = fullfile(t.folder, 'out'); mkdir(dest);
            results = partial.write(dest, MaxPixels=210);
            for j = 1:numel(paths)
                t.verifyEqual(readBytes(results{j}), readBytes(paths{j}));
            end
        end

        function suppliedDeferredBlockUsesCollectionTiming(t)
            source = fixtureMIECollection(); paths = source.write(t.folder);
            [member, ok, s] = nfx.File.read(paths{1});
            t.assertTrue(ok, s.message);
            image = member.images(1);
            [~, found, ~] = image.MTIMSA();
            t.assertTrue(found);
            records = image.tre_records;
            image = image.removeTRE(records(strcmp({records.tag}, 'MTIMSA')).id);
            c = source; c.blocks(1).image = image;
            for category = {'MS.M', 'MS'}
                c.blocks(1).image.header.icat = category{1};
                t.assertTrue(c.validate().valid);
                [partial, ok, s] = c.readBlock(1);
                t.assertTrue(ok, s.message);
                t.verifyEqual(partial.blocks(1).image.data, source.blocks(1).image.data);
                t.verifyEqual(partial.blocks(1).image.header.icat, category{1});
                t.verifyFalse(c.blocks(1).image.pixelsLoaded);
                t.verifyTrue(partial.validate().valid);
                t.verifyFalse(partial.blocks(1).image.validate().valid);
                alone = nfx.File(header=c.header) + c.blocks(1).image;
                t.verifyError(@() alone.write(fullfile(t.folder, 'alone.ntf')), 'nfx:Invalid');
            end
            t.verifyFalse(image.pixelsLoaded);
            [~, ok, s] = image.read();
            t.verifyFalse(ok); t.verifyEqual(s.code, 'MalformedFile');
        end

        function failedMemberReadRetainsContextAndMetadataFlags(t)
            source = fixtureMIECollection();
            source.blocks(2).image = source.blocks(2).image + nfx.FREESA(7);
            paths = source.write(t.folder);
            bytes = readBytes(paths{1});
            at = strfind(char(bytes), 'FREESA00007');
            t.assertNumElements(at, 1);
            bytes(at + (0:5)) = uint8('UNKNWN');
            putBytes(paths{1}, bytes);
            [file, ok, s] = nfx.File.read(paths{1});
            t.assertTrue(ok, s.message);
            t.assertFalse(s.context_complete);
            t.assertFalse(s.metadata_complete);
            [~, ok, s] = file.readAll(MaxPixels=1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            t.verifyFalse(s.context_complete); t.verifyFalse(s.metadata_complete);
            [~, ok, s] = file.readSegment(0);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
            t.verifyFalse(s.context_complete); t.verifyFalse(s.metadata_complete);
            delete(paths{1});
            % The unknown TRE belongs to a different image in the file.
            [same, ok, s] = file.readSegment(1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'IOError');
            t.verifyFalse(s.context_complete); t.verifyFalse(s.metadata_complete);
            t.verifyFalse(s.pixels_complete); t.verifyFalse(same.context_complete);
            t.verifyFalse(any([same.images.pixelsLoaded]));
            t.verifyEqual(s.index, 1); t.verifyEqual(s.path, paths{1});
        end

        function blockErrorsRetainCollectionCoverage(t)
            source = fixtureMIECollection();
            source.blocks(2).image = source.blocks(2).image + nfx.FREESA(7);
            paths = source.write(t.folder);
            bytes = readBytes(paths{1});
            at = strfind(char(bytes), 'FREESA00007');
            t.assertNumElements(at, 1);
            bytes(at + (0:5)) = uint8('UNKNWN'); putBytes(paths{1}, bytes);
            [c, ok, s] = nfx.MIECollection.read(paths{end}, readAll=false);
            t.assertTrue(ok, s.message); t.assertFalse(s.metadata_complete);
            [same, ok, s] = c.readBlock(1, MaxPixels=1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            t.verifyFalse(s.metadata_complete); t.verifyFalse(s.pixels_complete);
            t.verifyFalse(same.blocks(1).image.pixelsLoaded);
            t.verifyEqual(s.scope, 'image'); t.verifyEqual(s.path, paths{1});
            [~, ok, s] = c.readBlock(1, Backend='bad');
            t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
            t.verifyFalse(s.metadata_complete); t.verifyEqual(s.index, 1);
            t.verifyEqual(s.scope, 'collection');
            [~, ok, s] = c.readBlock(0);
            t.verifyFalse(ok); t.verifyFalse(s.metadata_complete);
            [loaded, ok, s] = c.readBlock(1);
            t.assertTrue(ok, s.message); t.verifyFalse(s.metadata_complete);
            t.verifyTrue(loaded.blocks(1).image.pixelsLoaded);
        end

        function lateFailurePreservesEntireDeferredCollection(t)
            source = fixtureMIECollection(); paths = source.write(t.folder);
            [c, ok, s] = nfx.MIECollection.read(paths{end}, readAll=false);
            t.assertTrue(ok, s.message);
            dest = fullfile(t.folder, 'out'); mkdir(dest);
            old = source.write(dest);
            for k = 1:numel(old), putBytes(old{k}, uint8(k)); end
            delete(paths{end-1});
            [~, ok, s] = c.readBlock(numel(c.blocks));
            t.verifyFalse(ok); t.verifyEqual(s.code, 'IOError');
            for pass = [false true]
                t.verifyError(@() c.write(dest, PassThrough=pass, Overwrite=true), ...
                    'nfx:CollectionWrite');
                for k = 1:numel(old), t.verifyEqual(readBytes(old{k}), uint8(k)); end
                t.verifyEmpty(dir(fullfile(dest, '*.nfx-*')));
            end
        end

        function timingAboveFlintmaxRemainsExact(t, largeField)
            source = fixtureMIECollection(); source.blocks = source.blocks(1);
            first = '20260101000000.000000001'; last = '20270101000000.000000001';
            source.intervals = nfx.TMINTA(struct('time_interval_index', 1, ...
                'start_timestamp', first, 'end_timestamp', last));
            source.blocks.image.data = source.blocks.image.data(:,:,:,1);
            source.blocks.start_timestamp = first; source.blocks.end_timestamp = last;
            source.blocks.timing.base_timestamp = first;
            exact = bitshift(uint64(1), 53) + uint64(7);
            source.blocks.timing.dt = exact; source.blocks.timing.dt_multiplier = uint64(1);
            if strcmp(largeField, 'multiplier')
                source.blocks.timing.dt = uint64(1); source.blocks.timing.dt_multiplier = exact;
            end
            paths = source.write(t.folder);
            [copy, ok, status] = nfx.MIECollection.read(paths{end});
            t.assertTrue(ok, status.message);
            t.verifyEqual(copy.blocks.timing.dt, source.blocks.timing.dt);
            t.verifyEqual(copy.blocks.timing.dt_multiplier, source.blocks.timing.dt_multiplier);
            t.verifyEqual(copy.blocks.timing.base_timestamp, first);
        end

        function writerVariantsRoundTrip(t, variation)
            source = readerCollection(variation);
            original = source.plan(); paths = source.write(t.folder);
            [copy, ok, status] = nfx.MIECollection.read(paths{end});
            t.assertTrue(ok, status.message); t.verifyTrue(copy.validate().valid);
            actual = copy.plan(); verifyPlans(t, original, actual);
            output = fullfile(t.folder, 'copy'); mkdir(output); copy.write(output);
            for k = 1:numel(original)
                name = original(k).filename;
                t.verifyEqual(readBytes(fullfile(output, name)), readBytes(fullfile(t.folder, name)));
            end
            t.verifyEqual(nnz(~[copy.blocks.available]), nnz(~[source.blocks.available]));
            if ~isempty(copy.blocks)
                available = find([copy.blocks.available], 1);
                if ~isempty(available)
                    t.verifyClass(copy.blocks(available).timing.dt, 'uint64');
                    copy.blocks(available).image.header.icom = 'Independent edit';
                    t.verifyNotEqual(copy.blocks(available).image.header.icom, ...
                        source.blocks(available).image.header.icom);
                end
            end
        end

        function explicitListsAllowAnyOrderAndNoManifest(t)
            source = fixtureMIECollection(); source.manifest = false;
            paths = source.write(t.folder);
            [copy, ok, status] = nfx.MIECollection.read(string(paths(end:-1:1)));
            t.assertTrue(ok, status.message); t.verifyFalse(copy.manifest);
            verifyPlans(t, source.plan(), copy.plan());
            [copy, ok, status] = nfx.MIECollection.read(paths(end:-1:1));
            t.assertTrue(ok, status.message); verifyPlans(t, source.plan(), copy.plan());
        end

        function completeContextsRestoreForeignFrameMetadata(t, contextSource)
            source = fixtureMIECollection(); rpc = fixtureRPC();
            leaf = nfx.CONTXA(context_type='FR', index_list='2-3') + rpc;
            wrapper = hierarchy('CS', '2', 'TI', '2', ...
                hierarchy('CM', '1', 'TB', '1', leaf));
            template = nfx.File(header=source.header) + wrapper;
            if strcmp(contextSource, 'manifest'), source.manifest_template = template;
            else
                source.file_templates = struct('camera_set_index', 1, ...
                    'time_interval_index', 1, 'file', template);
            end
            paths = source.write(t.folder);
            [copy, ok, status] = nfx.MIECollection.read(paths{end});
            t.assertTrue(ok, status.message); verifyPlans(t, source.plan(), copy.plan());
            planned = copy.plan(); file = planned(end).file;
            records = file.effectiveTREs(1, 1);
            t.verifyEmpty(records(strcmp({records.tag}, 'RPC00B')));
            values = file.effectiveTREs(1, 2); selected = values(strcmp({values.tag}, 'RPC00B'));
            t.verifyEqual(selected.payload, rpc.payload());
            for k = 1:numel(paths)
                [single, ok, status] = nfx.File.read(paths{k}, readAll=true);
                t.assertTrue(ok, status.message);
                t.verifyFalse(single.context_complete); t.verifyFalse(status.context_complete);
                report = single.validate(); t.verifyFalse(report.valid);
                t.verifyTrue(any(strcmp({report.issues.id}, 'CollectionContextRequired')));
                if ~isempty(single.images)
                    t.verifyError(@() single.effectiveTREs(1), 'nfx:CollectionContextRequired');
                    [~, ok, status] = single.indexImages(0);
                    t.verifyFalse(ok);
                    t.verifyFalse(status.context_complete);
                end
            end
        end

        function missingRequiredFileIsNotAnUnavailableBlock(t)
            source = readerCollection('unavailable'); paths = source.write(t.folder);
            delete(paths{1});
            [copy, ok, status] = nfx.MIECollection.read(paths{end});
            t.verifyFalse(ok); t.verifyEqual(status.code, 'MissingFile');
            t.verifyEqual(status.path, paths{1}); t.verifyEmpty(copy.blocks);
        end

        function aggregateLimitsAreExact(t)
            source = fixtureMIECollection(); paths = source.write(t.folder);
            bytes = 0; pixels = 0; planned = source.plan();
            for k = 1:numel(paths), info = dir(paths{k}); bytes = bytes + info.bytes; end
            for k = 1:numel(planned)
                for image = planned(k).file.images, pixels = pixels + numel(image.data); end
            end
            [copy, ok, status] = nfx.MIECollection.read(paths{end}, ...
                MaxBytes=bytes, MaxPixels=pixels, MaxFiles=numel(paths));
            t.assertTrue(ok, status.message); t.verifyNumElements(copy.blocks, 7);
            [~, ok, status] = nfx.MIECollection.read(paths{end}, MaxBytes=bytes - 1);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'ResourceLimit');
            [~, ok, status] = nfx.MIECollection.read(paths{end}, MaxPixels=pixels - 1);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'ResourceLimit');
            [~, ok, status] = nfx.MIECollection.read(paths{end}, MaxFiles=numel(paths) - 1);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'ResourceLimit');
        end

        function invalidSourcesUseDiagnostics(t, invalidSource)
            [copy, ok, status] = nfx.MIECollection.read(invalidSource);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'InvalidInput'); t.verifyEmpty(copy.blocks);
        end

        function invalidLimitsUseDiagnostics(t, invalidLimit)
            [~, ok, status] = nfx.MIECollection.read('unused', MaxBytes=invalidLimit);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'InvalidInput');
            [~, ok, status] = nfx.MIECollection.read('unused', MaxPixels=invalidLimit);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'InvalidInput');
            [~, ok, status] = nfx.MIECollection.read('unused', MaxFiles=invalidLimit);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'InvalidInput');
        end

        function conflictingFilesAndBrokenIndicesFail(t, damage)
            source = fixtureMIECollection(); paths = source.write(t.folder);
            target = paths{1}; raw = readBytes(target); input = paths{end};
            switch damage
                case 'definitions'
                    at = strfind(char(raw), 'MIMCSA'); raw(at(1) + 11) = uint8('X');
                case 'mapping'
                    at = strfind(char(raw), 'MTIMFA'); raw(at(1) + 11 + 36 + 2) = uint8('2');
                case 'timing'
                    at = strfind(char(raw), 'MTIMSA'); raw(at(1) + 11 + 2) = uint8('2');
                case 'layer'
                    at = strfind(char(raw), 'MTIMSA'); raw(at(1) + 11 + 3) = uint8('X');
                case 'filename'
                    target = fullfile(t.folder, 'foreign.ntf'); input = [paths(2:end) {target}];
                otherwise
                    target = paths{end}; raw = readBytes(target);
                    [index, indexed] = nfx.internal.indexNITF(raw); t.assertTrue(indexed);
                    first = index.texts(1).location.dataOffset + 1;
                    if strcmp(damage, 'listID')
                        raw(index.texts(1).location.headerOffset + 9) = uint8('2');
                    elseif strcmp(damage, 'listPath')
                        raw(first:first + 2) = uint8('../');
                    elseif strcmp(damage, 'listDuplicate')
                        names = {source.plan().filename};
                        raw(first + numel(names{1}) + 2 + (0:numel(names{1}) - 1)) = uint8(names{1});
                    else
                        raw(first + numel('synthetic.c0i0.ntf') + 2) = uint8('z');
                    end
            end
            putBytes(target, raw);
            [copy, ok, status] = nfx.MIECollection.read(input);
            t.verifyFalse(ok, damage); t.verifyNotEqual(status.code, 'OK');
            t.verifyEmpty(copy.blocks); t.verifyEmpty(copy.base_name);
        end

        function duplicateAndIncompleteExplicitListsFail(t)
            source = fixtureMIECollection(); paths = source.write(t.folder);
            [~, ok, status] = nfx.MIECollection.read([paths paths(1)]);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'MalformedFile');
            [~, ok, status] = nfx.MIECollection.read(paths(2:end));
            t.verifyFalse(ok); t.verifyEqual(status.code, 'MalformedFile');
        end

        function nonAsciiFilenameUsesAnUnsupportedDiagnostic(t)
            source = fixtureFile(); path = fullfile(t.folder, [char(9731) '.i1.ntf']);
            source.write(path);
            [copy, ok, status] = nfx.MIECollection.read({path});
            t.verifyFalse(ok); t.verifyEqual(status.code, 'UnsupportedFeature');
            t.verifyEmpty(copy.base_name);
        end
    end
end

function collection = readerCollection(variation)
    collection = fixtureMIECollection();
    switch variation
        case 'manifestMappings', collection.manifest_mtimfa = true;
        case {'unavailable', 'allUnavailable'}
            collection.manifest_mtimfa = true;
            indices = [1 4];
            if strcmp(variation, 'allUnavailable'), indices = 1:numel(collection.blocks); end
            for k = indices
                collection.blocks(k).available = false;
                collection.blocks(k).image = nfx.ImageSegment();
            end
        case 'metadataOnly', collection.blocks = nfx.MotionBlock.empty(1, 0);
        case 'interleaved', collection.blocks = collection.blocks([1 3 2 4:7]);
        case 'quicklook'
            image = collection.blocks(1).image; image.data = image.data(:,:,:,1);
            image.header.icom = 'First visible frame selected for overview.';
            timing = collection.blocks(1).timing; timing.layer_id = 'VIS';
            timing.number_frames = 1; timing.nominal_frame_rate = 0;
            timing.dt = zeros(1, 0, 'uint64'); timing.base_timestamp = '20260915120000.040000000';
            collection.quicklooks = image + timing;
        case 'templates'
            header = collection.header; header.ftitle = 'Local template metadata';
            template = nfx.File(header=header) + fixtureText('Preserved note') + ...
                nfx.FREESA(9);
            collection.manifest_template = template;
            collection.file_templates = struct('camera_set_index', 1, ...
                'time_interval_index', 1, 'file', template + fixtureCSATTB());
    end
end

function verifyPlans(t, first, second)
    t.assertEqual({second.filename}, {first.filename});
    for k = 1:numel(first)
        a = first(k).file; b = second(k).file;
        t.verifyTrue(b.context_complete);
        t.verifyEqual(b.header.bytes(), a.header.bytes());
        t.verifyEqual({b.tre_records.payload}, {a.tre_records.payload});
        t.verifyEqual({b.des.data}, {a.des.data});
        for j = 1:numel(a.images)
            t.verifyEqual(b.images(j).data, a.images(j).data);
            t.verifyEqual(b.images(j).MTIMSA().payload(), a.images(j).MTIMSA().payload());
            for frame = 1:a.images(j).number_frames
                t.verifyEqual(b.effectiveTREs(j, frame), a.effectiveTREs(j, frame));
            end
        end
    end
end

function value = hierarchy(first, indices, second, other, leaf)
    value = nfx.CONTXA(context_type=first, index_list=indices) + ...
        (nfx.CONTXA(context_type=second, index_list=other) + leaf);
end
