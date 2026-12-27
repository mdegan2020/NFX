classdef ImageIndexTest < NfxTest
    %ImageIndexTest - Opt-in source directories never own decoded samples
    properties (TestParameter)
        backend = {'matlab', 'auto'}
        bits = {8, 12, 16}
    end
    methods (Test)
        function ncAndValueSemantics(t)
            path = fullfile(t.folder, 'one.ntf');
            bytes = literalReaderFile();
            putBytes(path, bytes);
            [file, ok, s] = nfx.File.read(path, MaxBytes=numel(bytes)-1);
            t.assertTrue(ok, s.message);
            t.verifyFalse(file.images.isIndexed);
            [copy, ok, s] = file.indexImages();
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.pixels_complete);
            t.verifyTrue(copy.images.isIndexed);
            t.verifyFalse(copy.images.pixelsLoaded);
            t.verifyFalse(file.images.isIndexed);
            t.verifyEqual(copy.images.readRegion(MaxBytes=1), uint8(197));
            [indexed, ok, s] = nfx.File.read(path, IndexImages=true, MaxBytes=numel(bytes)-1);
            t.assertTrue(ok, s.message);
            t.verifyTrue(indexed.images.isIndexed);
            loaded = indexed.readAll();
            t.verifyFalse(loaded.images.isIndexed);
            t.verifyTrue(loaded.images.pixelsLoaded);
            t.verifyTrue(indexed.images.isIndexed);
            replaced = indexed.images;
            replaced.data = uint8(217);
            t.verifyFalse(replaced.isIndexed);
            t.verifyEqual(replaced.readRegion(), uint8(217));
            t.verifyFalse(loaded.indexImages().images.isIndexed);
        end

        function optionsAndEmptySources(t)
            path = fullfile(t.folder, 'options.ntf');
            putBytes(path, literalJPEG());
            file = nfx.File.read(path);
            for v = {0, 1, [], [true true], "true"}
                [f, ok, s] = nfx.File.read(path, IndexImages=v{1});
                t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput'); t.verifyEmpty(f.images);
            end
            for indices = {0, [1 1], 2, [1; 2], '1'}
                [f, ok, s] = file.indexImages(indices{1});
                t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
                t.verifyFalse(f.images.isIndexed);
            end
            for args = {{'MaxBytes', 0}, {'MaxBytes', Inf}, {'MemoryWarningBytes', -1}}
                [im, ok, s] = file.images.index(args{1}{:});
                t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
                t.verifyFalse(im.isIndexed);
                [f, ok, s] = file.indexImages(1, args{1}{:});
                t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
                t.verifyFalse(f.images.isIndexed);
            end
            [empty, ok, s] = nfx.File().indexImages();
            t.verifyTrue(ok, s.message); t.verifyEmpty(empty.images);
            [im, ok, s] = nfx.ImageSegment().index();
            t.verifyTrue(ok, s.message); t.verifyFalse(im.isIndexed);
            t.verifyFalse(s.pixels_complete);
        end

        function c5SkipsUnrelatedFrames(t, backend, bits)
            [bytes, samples, raw, blocks] = literalJPEG(bits, RestartRows=2, Tight=true);
            path = fullfile(t.folder, 'prediction.ntf');
            putBytes(path, bytes);
            headers = numel(bytes) - numel(raw);
            [file, ok, s] = nfx.File.read(path, MaxPixels=1, MaxBytes=headers, Backend=backend);
            t.assertTrue(ok, s.message);
            [~, ok, s] = file.images.index();
            t.verifyEqual(ok, numel(raw) <= headers, s.message);
            [file, ok, s] = nfx.File.read(path, IndexImages=true, ...
                MaxBytes=numel(bytes)-1, Backend=backend);
            t.verifyFalse(ok); t.verifyEmpty(file.images); t.verifyEqual(s.code, 'ResourceLimit');
            file = nfx.File.read(path, MaxPixels=1, Backend=backend);
            im = file.images;
            args = {'Rows', [7 7], 'Columns', [11 11]};
            charge = numel(blocks{4});
            [~, ok, s] = im.readRegion(args{:}, MaxBytes=charge);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            [again, ok, s] = im.index(MaxBytes=numel(raw)-1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            t.verifyFalse(again.isIndexed);
            [again, ok, s] = im.index(MaxBytes=numel(raw));
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.pixels_complete); t.verifyTrue(again.isIndexed);
            t.verifyFalse(im.isIndexed); t.verifyEmpty(again.compression);
            again.header.icom = 'preserve the edit';
            [v, ok, s] = again.readRegion(args{:}, MaxBytes=charge);
            t.assertTrue(ok, s.message); t.verifyEqual(v, samples(end, end));
            [v, ok, s] = again.readRegion(args{:}, MaxBytes=charge-1);
            t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'ResourceLimit');
            [~, ok, s] = again.readRegion();
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            [again, ok, s] = again.index(MaxBytes=1);
            t.assertTrue(ok, s.message);
            [copy, ok, s] = again.read(MaxPixels=numel(samples));
            t.assertTrue(ok, s.message); t.verifyFalse(copy.isIndexed);
            t.verifyEqual(copy.data, samples);
            t.verifyEqual(strtrim(copy.header.icom), 'preserve the edit');
            [f, ok, s] = nfx.File.read(path, MaxBytes=numel(bytes), IndexImages=true);
            t.assertTrue(ok, s.message); t.verifyTrue(f.images.isIndexed);
            [f, ok, s] = nfx.File.read(path, MaxBytes=numel(bytes), ...
                IndexImages=true, readAll=true);
            t.assertTrue(ok, s.message); t.verifyFalse(f.images.isIndexed);
            t.verifyTrue(s.pixels_complete);
        end

        function maskedAddressing(t, backend)
            path = fullfile(t.folder, 'mask.ntf');
            for config = {{12, 'Gap', 92}, {8, 'Bands', 3}, ...
                    {14, 'Abpp', 11, 'Justification', 'L', 'Code', 16}, ...
                    {12, 'Omit', [], 'BMR', false, 'Gap', 92}, ...
                    {8, 'Omit', 1:4, 'Pad', [], 'TMR', false, 'Code', []}}
                [bytes, values, raw] = literalMaskedJPEG(config{1}{:});
                putBytes(path, bytes);
                [file, ok, s] = nfx.File.read(path, IndexImages=true, Backend=backend);
                t.assertTrue(ok, s.message);
                im = file.images;
                t.verifyTrue(im.isIndexed); t.verifyFalse(im.pixelsLoaded);
                for rect = [1 1 1 1; 2 7 4 10; 5 7 1 4; 7 7 11 11; 1 7 1 11].'
                    r = rect(1:2).'; c = rect(3:4).';
                    [v, ok, s] = im.readRegion(Rows=r, Columns=c);
                    t.assertTrue(ok, s.message);
                    t.verifyEqual(v, values(r(1):r(2), c(1):c(2), :));
                end
                t.verifyEqual(im.data, values);
                t.verifyFalse(im.pixelsLoaded);
                if raw(6) == 4
                    [v, ok, s] = im.readRegion(Rows=[1 2], Columns=[2 3], MaxBytes=1);
                    t.assertTrue(ok, s.message); t.verifyEqual(v, values(1:2, 2:3, :));
                end
            end
        end

        function maskBudget(t)
            path = fullfile(t.folder, 'mask.ntf');
            [bytes, data, raw, ~, offsets] = literalMaskedJPEG(12, Gap=34);
            putBytes(path, bytes);
            meta = numel(bytes) - numel(raw);
            [~, ok, s] = nfx.File.read(path, IndexImages=true, MaxBytes=meta+44+28);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            [f, ok, s] = nfx.File.read(path, IndexImages=true, MaxBytes=meta+44+29);
            t.assertTrue(ok, s.message);
            cost = numel(raw) - 44 - 34 - offsets(3);
            args = {'Rows', [6 6], 'Columns', [1 1]};
            [v, ok, s] = f.images.readRegion(args{:}, MaxBytes=cost);
            t.assertTrue(ok, s.message); t.verifyEqual(v, data(6, 1));
            [~, ok, s] = f.images.readRegion(args{:}, MaxBytes=cost-1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            [bytes, ~, raw] = literalMaskedJPEG(12, Gap=34, BMR=false, Omit=[]);
            putBytes(path, bytes); f = nfx.File.read(path);
            [~, ok, s] = f.images.index(MaxBytes=numel(raw)-35);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            [~, ok, s] = f.images.index(MaxBytes=numel(raw)-34);
            t.verifyTrue(ok, s.message);
        end

        function damagedFramesAndDirectory(t)
            path = fullfile(t.folder, 'damaged.ntf');
            [~, ~, raw] = literalJPEG();
            putBytes(path, literalJPEG(12, Payload=[raw uint8(0)]));
            [~, ok, s] = nfx.File.read(path, IndexImages=true);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'MalformedFile');
            t.verifyEqual(s.offset, 847 + numel(raw));
            [~, ~, ~, blocks] = literalJPEG(12, AppEveryBlock=true);
            comment = uint8([255 254 255 255 repmat([255 217], 1, 32766) 0]);
            blocks{1} = [blocks{1}(1:29) comment blocks{1}(30:end)];
            putBytes(path, literalJPEG(12, Payload=[blocks{:}]));
            [f, ok, s] = nfx.File.read(path, IndexImages=true);
            t.assertTrue(ok, s.message); t.verifyTrue(f.images.isIndexed);
            blocks{3}(1) = 0;
            putBytes(path, literalJPEG(12, Payload=[blocks{:}]));
            [bad, ok, s] = nfx.File.read(path, IndexImages=true);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'MalformedFile');
            t.verifyEqual(s.offset, 847 + numel(blocks{1}) + numel(blocks{2}));
            t.verifyEmpty(bad.images);
            [~, ~, stream, ~, offsets] = literalMaskedJPEG(12);
            for at = [20 23 36 44+16]
                changed = stream;
                changed(at) = bitxor(changed(at), uint8(7));
                putBytes(path, literalJPEG(12, IC='M5', Payload=changed));
                [~, ok, s] = nfx.File.read(path, IndexImages=true);
                t.verifyFalse(ok); t.verifyEqual(s.code, 'MalformedFile');
            end
            % A plausible shifted offset is detected when the frame is read.
            changed = stream; changed(24) = bitxor(changed(24), uint8(7));
            putBytes(path, literalJPEG(12, IC='M5', Payload=changed));
            [f, ok, s] = nfx.File.read(path, IndexImages=true);
            t.assertTrue(ok, s.message);
            [~, ok, s] = f.images.readRegion(Rows=[5 7], Columns=[1 4]);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'MalformedFile');
            % A valid BMR indexes later blocks without inspecting their contents.
            stream(44 + offsets(3) + 1) = 0;
            putBytes(path, literalJPEG(12, IC='M5', Payload=stream));
            [f, ok, s] = nfx.File.read(path, IndexImages=true);
            t.assertTrue(ok, s.message);
            [v, ok, s] = f.images.readRegion(Rows=[5 7], Columns=[1 4]);
            t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'MalformedFile');
            t.verifyEqual(s.offset, 847 + 44 + offsets(3));
        end

        function sourceIdentityAndSave(t)
            path = fullfile(t.folder, 'identity.ntf');
            bytes = literalJPEG();
            putBytes(path, bytes); file = nfx.File.read(path);
            indexed = file.indexImages();
            saved = fullfile(t.folder, 'image.mat');
            save(saved, 'indexed');
            result = load(saved, 'indexed'); im = result.indexed.images;
            t.verifyTrue(im.isIndexed);
            t.verifyEqual(im.readRegion(), file.images.readRegion());
            putBytes(path, [bytes 0]);
            [unchanged, ok, s] = file.indexImages();
            t.verifyFalse(ok); t.verifyEqual(s.code, 'SourceChanged');
            t.verifyFalse(unchanged.images.isIndexed);
            [~, ok, s] = im.index();
            t.verifyFalse(ok); t.verifyEqual(s.code, 'SourceChanged');
            [~, ok, s] = im.readRegion();
            t.verifyFalse(ok); t.verifyEqual(s.code, 'SourceChanged');
            delete(path);
            [~, ok, s] = indexed.indexImages();
            t.verifyFalse(ok); t.verifyEqual(s.code, 'IOError');
            t.verifyTrue(indexed.images.isIndexed);
        end

        function preparationIncludesMetadata(t)
            path = fullfile(t.folder, 'overhead.ntf');
            [bytes, ~, raw] = literalJPEG(12, Size=[32 32], Block=[8 8]);
            putBytes(path, bytes);
            threshold = numel(raw) + 16 * 16;
            t.verifyWarning(@() nfx.File.read(path, IndexImages=true, ...
                MemoryWarningBytes=threshold), 'nfx:MemoryUsage');
            f = nfx.File.read(path);
            t.verifyWarning(@() f.images.index(MemoryWarningBytes=threshold), 'nfx:MemoryUsage');
            t.verifyWarning(@() f.indexImages(1, MemoryWarningBytes=threshold), 'nfx:MemoryUsage');
        end

        function memoryAndFailurePriority(t)
            path = fullfile(t.folder, 'threshold.ntf');
            [bytes, ~, ~, blocks] = literalJPEG();
            putBytes(path, bytes);
            file = nfx.File.read(path);
            indexed = file.images.index();
            t.verifyWarning(@() file.images.index(MemoryWarningBytes=1), 'nfx:MemoryUsage');
            state = warning('error', 'nfx:MemoryUsage');
            restore = onCleanup(@() warning(state));
            t.verifyError(@() file.indexImages(1, MemoryWarningBytes=1), 'nfx:MemoryUsage');
            [~, ok, s] = file.indexImages(1, MaxBytes=1, MemoryWarningBytes=1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            args = {'Rows', [1 1], 'Columns', [1 1], 'MemoryWarningBytes', 0};
            [~, ok, s] = indexed.readRegion(args{:}, MaxBytes=numel(blocks{1})-1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            t.verifyError(@() indexed.readRegion(args{:}, MaxBytes=numel(blocks{1})), ...
                'nfx:MemoryUsage');
        end
    end
end
