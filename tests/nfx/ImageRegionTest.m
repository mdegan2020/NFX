classdef ImageRegionTest < NfxTest
    properties (TestParameter)
        backend = {'matlab', 'auto'}
        type = {'uint8', 'uint16'}
        shape = {[7 9 1 1], [7 9 3 1], [7 9 1 3], [7 9 5 3]}
        badRange = {[], 1, [1 3 4], [2 1], [1; 2], [0 1], [1 12], ...
            [1 Inf], [1 1.5], [NaN 1], [1 1i], sparse([1 2]), '12', {1 2}}
        badLevel = {-1, 6, [], [0 1], NaN, Inf, 0.5, 1i, false, "1"}
        jpeg = {'C5', 'M5', 'left', 'rgb', 'maskedRgb', 'omitted'}
    end
    methods (Test)
        function nativeShapesAndBlockOffsets(t, backend, type, shape)
            data = reshape(cast(mod((1:prod(shape)) * 37, ...
                double(intmax(type)) + 1), type), shape);
            if shape(4) > 1
                original = fixtureMotion(data);
            elseif shape(3) == 3
                original = fixtureFile(data, 'RGB');
            else
                original = fixtureFile(data);
            end
            path = fullfile(t.folder, 'region.ntf'); original.write(path);
            [file, ok, s] = nfx.File.read(path, Backend=backend);
            t.assertTrue(ok, s.message);
            image = file.images;
            ranges = [1 1 1 1; 3 5 4 6; 4 6 5 8; 6 7 8 9; 7 7 9 9; 1 7 1 9];
            compareChips(t, image, data, ranges);
            [indexed, ok, s] = image.index(MaxBytes=1);
            t.assertTrue(ok, s.message);
            t.verifyTrue(indexed.isIndexed);
            compareChips(t, indexed, data, ranges);
            t.verifyEqual(image.readRegion(Rows=uint32([1 2])), data(1:2, :, :, :));
            t.verifyEqual(image.readRegion(Columns=[3 9]), data(:, 3:9, :, :));
            t.verifyEqual(image.readRegion(), data);
            sampleCount = prod(shape(3:4));
            bytes = 3 * 4 * sampleCount * (1 + isa(data, 'uint16'));
            one = bytes / shape(4);
            for k = 1:shape(4)
                args = {'Frame', uint32(k), 'Rows', [6 7], 'Columns', [8 9]};
                expected = data(6:7, 8:9, :, k);
                [v, ok, s] = indexed.readRegion(args{:}, ...
                    MaxBytes=4 * one, MaxPixels=4 * shape(3));
                t.assertTrue(ok, s.message); t.verifyEqual(v, expected);
                t.verifyEqual(original.images.readRegion(args{:}), expected);
                t.verifyEqual(image.readRegion(Frame=k), data(:, :, :, k));
                [v, ok, s] = image.readRegion(args{:}, MaxBytes=4 * one - 1);
                verifyFailure(t, v, ok, s, 'ResourceLimit');
                [v, ok, s] = image.readRegion(args{:}, MaxPixels=4 * shape(3) - 1);
                verifyFailure(t, v, ok, s, 'ResourceLimit');
            end
            [v, ok, s] = image.readRegion(Rows=[7 7], Columns=[9 9], ...
                MaxBytes=bytes, MaxPixels=sampleCount);
            t.assertTrue(ok, s.message);
            t.verifyEqual(v, data(7, 9, :, :));
            [v, ok, s] = image.readRegion(Rows=[7 7], Columns=[9 9], MaxBytes=bytes - 1);
            verifyFailure(t, v, ok, s, 'ResourceLimit');
            [v, ok, s] = image.readRegion(Rows=[3 4], Columns=[4 5], ...
                MaxPixels=4 * sampleCount - 1);
            verifyFailure(t, v, ok, s, 'ResourceLimit');
            t.verifyFalse(file.images.pixelsLoaded);
        end

        function invalidFrameSelection(t)
            file = fixtureMotion();
            for k = {[], true, '1', [1 2], 0, -1, 4, 1.5, NaN, Inf, 1i}
                [v, ok, s] = file.images.readRegion(Frame=k{1});
                verifyFailure(t, v, ok, s, 'InvalidInput');
            end
        end

        function returnedArrayIsIndependent(t)
            [original, image] = fixtureFile();
            path = fullfile(t.folder, 'independent.ntf'); original.write(path);
            [file, ok, s] = nfx.File.read(path, MaxPixels=1);
            t.assertTrue(ok, s.message);
            [v, ok, s] = file.images.readRegion(Rows=[1 2], Columns=[1 2]);
            verifyFailure(t, v, ok, s, 'ResourceLimit');
            [loaded, ok, s] = file.images.read(MaxPixels=35);
            t.assertTrue(ok, s.message);
            delete(path);
            [v, ok, s] = loaded.readRegion(Rows=[1 2], Columns=[1 2], MaxBytes=1);
            t.assertTrue(ok, s.message);
            t.verifyTrue(s.pixels_complete);
            t.verifyEqual(v, image.data(1:2, 1:2));
            v(1) = 0;
            t.verifyNotEqual(loaded.data(1), v(1));
            [v, ok, s] = file.images.readRegion(Rows=[1 1], Columns=[1 1]);
            verifyFailure(t, v, ok, s, 'IOError');
            t.verifyEqual(s.path, path); t.verifyEqual(s.index, 1);
            putBytes(path, uint8(0));
            [v, ok, s] = file.images.readRegion(Rows=[1 1], Columns=[1 1]);
            verifyFailure(t, v, ok, s, 'SourceChanged');
        end

        function outOfBoundsAndNonIntegral(t, badRange)
            im = nfx.ImageSegment(ones(5, 7, 'uint8'));
            [v, ok, s] = im.readRegion(Rows=badRange);
            verifyFailure(t, v, ok, s, 'InvalidInput');
            [v, ok, s] = im.readRegion(Columns=badRange);
            verifyFailure(t, v, ok, s, 'InvalidInput');
        end

        function invalidReductions(t, badLevel)
            [v, ok, s] = nfx.ImageSegment(uint8(2)).readRegion(Reduction=badLevel);
            verifyFailure(t, v, ok, s, 'InvalidInput');
        end

        function optionsAndEmpty(t)
            im = nfx.ImageSegment(uint16(3));
            [v, ok, s] = nfx.ImageSegment().readRegion();
            verifyFailure(t, v, ok, s, 'InvalidInput');
            for args = {{'Threads', 0}, {'MaxPixels', -1}, {'MaxBytes', Inf}, ...
                    {'MemoryWarningBytes', -1}, {'Backend', 'mex'}, ...
                    {'JPEG2000Backend', 'bad'}, {'JPEG2000Threads', [1 1]}}
                opt = args{1};
                [v, ok, s] = im.readRegion(opt{:});
                verifyFailure(t, v, ok, s, 'InvalidInput');
            end
            [v, ok, s] = im.readRegion(Reduction=1);
            verifyFailure(t, v, ok, s, 'UnsupportedFeature');
            t.verifyWarning(@() im.readRegion(MemoryWarningBytes=1), 'nfx:MemoryUsage');
        end

        function touchesOnlySelectedNCBlocks(t, backend)
            original = fixtureFile();
            path = fullfile(t.folder, 'padding.ntf'); original.write(path);
            raw = readBytes(path); raw(end) = 77; putBytes(path, raw);
            [file, ok, s] = nfx.File.read(path, Backend=backend);
            t.assertTrue(ok, s.message);
            im = file.images;
            t.verifyEqual(im.readRegion(Rows=[1 1], Columns=[1 1]), original.images.data(1));
            [v, ok, s] = im.readRegion(Rows=[5 5], Columns=[7 7]);
            verifyFailure(t, v, ok, s, 'UnsupportedFeature');
            t.verifyEqual(s.offset, numel(raw) - 24);
            t.verifyFalse(s.pixels_complete);
            t.verifyWarning(@() im.readRegion(Rows=[1 1], Columns=[1 1], ...
                MemoryWarningBytes=0), 'nfx:MemoryUsage');
        end

        function sourceChangePrecedesDecoderFailure(t)
            filename = fullfile(t.folder, 'changed.ntf');
            raw = literalReaderFile();
            index = nfx.internal.indexNITF(raw);
            source = nfx.internal.emptyImageSource();
            source.path = filename; source.length = numel(raw); source.index = 1;
            source.entry = index.images;
            source.fileHeader = raw(1:index.hl);
            source.imageHeader = raw(index.hl+1:index.images.location.dataOffset);
            for failIO = [false true]
                putBytes(filename, raw);
                info = dir(filename); source.modified = info.datenum;
                read = @(fid) changeDuringRead(fid, failIO);
                [v, ok, s] = nfx.internal.loadImageSource(source, 1, read);
                verifyFailure(t, v, ok, s, 'SourceChanged');
                t.verifyEqual(s.offset, index.images.location.dataOffset);
                t.verifyEqual(s.path, filename); t.verifyEqual(s.index, 1);
            end
        end

        function verifiesSourcePrecisionAtSelectedSamples(t, backend)
            original = fixtureFile();
            path = fullfile(t.folder, 'precision.ntf'); original.write(path);
            raw = readBytes(path);
            k = numel(raw) - original.images.li;
            raw(k + 1) = 255; putBytes(path, raw);
            [file, ok, s] = nfx.File.read(path, Backend=backend);
            t.assertTrue(ok, s.message);
            [v, ok, s] = file.images.readRegion(Rows=[1 1], Columns=[1 1]);
            verifyFailure(t, v, ok, s, 'MalformedFile');
            t.verifyEqual(file.images.readRegion(Rows=[2 2], Columns=[1 1]), ...
                original.images.data(2));
        end

        function validatesSelectedCloudCodes(t, backend)
            path = fullfile(t.folder, 'cloud.ntf');
            for percent = [false true]
                data = uint8([0 253; 254 255]);
                if percent, data(2, 2) = 100; end
                base = fixtureFile(data);
                h = base.images.header; h.icat = 'CLOUD'; h.iid1 = 'CLOUDCOVER';
                if percent, h.isubcat_text = 'CLDPCT'; end
                image = nfx.ImageSegment(data, header=h) + fixtureAdditionalTRE('CSCCGA');
                source = nfx.File(header=base.header) + image;
                source.write(path, Overwrite=true);
                bytes = readBytes(path); index = nfx.internal.indexNITF(bytes);
                bytes(index.images.location.dataOffset + 1) = 1 + 100 * percent;
                putBytes(path, bytes);
                [f, ok, s] = nfx.File.read(path, Backend=backend);
                t.assertTrue(ok, s.message);
                [v, ok, s] = f.images.readRegion(Rows=[1 1], Columns=[1 1]);
                verifyFailure(t, v, ok, s, 'MalformedFile');
                [v, ok, s] = f.images.readRegion(Rows=[2 2], Columns=[2 2]);
                t.assertTrue(ok, s.message); t.verifyEqual(v, data(2, 2));
            end
        end

        function predictiveRegions(t, backend, jpeg)
            switch jpeg
                case 'C5'
                    [bytes, data] = literalJPEG(16, Tight=true);
                case 'M5'
                    [bytes, data] = literalMaskedJPEG(12);
                case 'left'
                    [bytes, data] = literalJPEG(12, Justification='L', Abpp=10);
                case 'rgb'
                    [bytes, data] = literalJPEG(8, Bands=3, Predictor=7);
                case 'maskedRgb'
                    [bytes, data] = literalMaskedJPEG(8, Bands=3, Omit=[], ...
                        BMR=false, Tight=false);
                otherwise
                    [bytes, data] = literalMaskedJPEG(8, Omit=1:4, Pad=[], TMR=false);
            end
            path = fullfile(t.folder, 'jpeg.ntf'); putBytes(path, bytes);
            [file, ok, s] = nfx.File.read(path, Backend=backend, Threads=4);
            t.assertTrue(ok, s.message);
            im = file.images;
            compareChips(t, im, data, ...
                [1 1 1 1; 1 1 7 7; 2 4 8 10; 4 5 6 7; 5 7 4 11; 7 7 11 11; 1 7 1 11]);
            [v, ok, s] = im.readRegion(Reduction=1);
            verifyFailure(t, v, ok, s, 'UnsupportedFeature');
            [v, ok, s] = im.readRegion(MaxBytes=im.li - 1);
            verifyFailure(t, v, ok, s, 'ResourceLimit');
            t.verifyWarning(@() im.readRegion(MemoryWarningBytes=0), 'nfx:MemoryUsage');
            [loaded, ok, s] = im.read();
            t.assertTrue(ok, s.message);
            t.verifyEqual(loaded.data, data);
            t.verifyEqual(loaded.readRegion(Columns=[6 8]), data(:, 6:8, :));
        end

        function sequentialBudgetPrecedesWorkspace(t, backend)
            path = fullfile(t.folder, 'budget.ntf');
            state = warning('error', 'nfx:MemoryUsage');
            restore = onCleanup(@() warning(state));
            for masked = [false true]
                if masked
                    raw = literalMaskedJPEG(12, BMR=false, Omit=[], Gap=64);
                    maskBytes = 28;
                else
                    raw = literalJPEG(12);
                    maskBytes = 0;
                end
                putBytes(path, raw);
                [f, ok, s] = nfx.File.read(path, Backend=backend);
                t.assertTrue(ok, s.message);
                % Reaching block 3 requires at least 120 encoded bytes.
                % Avoid even the allocation warning on impossible requests.
                args = {'Rows', [5 5], 'Columns', [1 1], 'MemoryWarningBytes', 0};
                [v, ok, s] = f.images.readRegion(args{:}, MaxBytes=maskBytes + 119);
                verifyFailure(t, v, ok, s, 'ResourceLimit');
                t.verifyError(@() f.images.readRegion(args{:}), 'nfx:MemoryUsage');
            end
            t.verifyError(@() nfx.ImageSegment(uint8(5)).readRegion( ...
                MemoryWarningBytes=0), 'nfx:MemoryUsage');
        end

        function directMaskedReadBudget(t, backend)
            path = fullfile(t.folder, 'masked.ntf');
            [bytes, data, raw, ~, offsets] = literalMaskedJPEG(12, Gap=64);
            putBytes(path, bytes);
            [file, ok, s] = nfx.File.read(path, Backend=backend);
            t.assertTrue(ok, s.message);
            image = file.images;
            % The mask has 44 bytes plus an unused 64-byte gap. For block 3
            % read the SOI and APP6 of block 2, skipping its complete scan.
            amount = 44 + 29 + numel(raw) - (44 + 64 + offsets(3));
            args = {'Rows', [5 5], 'Columns', [1 1]};
            [v, ok, s] = image.readRegion(args{:}, MaxBytes=amount);
            t.assertTrue(ok, s.message); t.verifyEqual(v, data(5, 1));
            [v, ok, s] = image.readRegion(args{:}, MaxBytes=amount - 1);
            verifyFailure(t, v, ok, s, 'ResourceLimit');
            [v, ok, s] = image.readRegion(Rows=[1 1], Columns=[1 1], MaxBytes=44+29);
            t.assertTrue(ok, s.message); t.verifyEqual(v, data(1, 1));
            [v, ok, s] = image.readRegion(Rows=[1 1], Columns=[7 7], ...
                MaxBytes=44 + offsets(3));
            t.assertTrue(ok, s.message); t.verifyEqual(v, data(1, 7));
        end

        function checksDirectoryAndFirstHeader(t, backend)
            path = fullfile(t.folder, 'badmask.ntf');
            [~, ~, raw, ~, offsets] = literalMaskedJPEG(12);
            for at = [20 24 36 44+16 44+offsets(3)+2]
                changed = raw;
                changed(at) = bitxor(changed(at), uint8(7));
                putBytes(path, literalJPEG(12, IC='M5', Payload=changed));
                [f, ok, s] = nfx.File.read(path, Backend=backend);
                t.assertTrue(ok, s.message);
                [v, ok, s] = f.images.readRegion(Rows=[6 6], Columns=[1 1]);
                verifyFailure(t, v, ok, s, 'MalformedFile');
                if at > 44 + offsets(3)
                    t.verifyEqual(s.offset, 847 + 44 + offsets(3));
                end
            end
        end

        function selectiveSequentialRead(t, backend)
            [~, data, ~, blocks] = literalJPEG(12, AppEveryBlock=true);
            % Force a window refill, with marker-like bytes in a comment.
            comment = uint8([255 254 255 255 repmat([255 217], 1, 32766) 0]);
            blocks{1} = [blocks{1}(1:29) comment blocks{1}(30:end)];
            amount = numel(blocks{1}) + numel(blocks{2});
            % Damage an unselected frame after the end of the requested scan.
            blocks{3}(1) = 0;
            path = fullfile(t.folder, 'sequential.ntf');
            putBytes(path, literalJPEG(12, Payload=[blocks{:}]));
            [f, ok, s] = nfx.File.read(path, Backend=backend);
            t.assertTrue(ok, s.message);
            args = {'Rows', [2 2], 'Columns', [7 7]};
            [v, ok, s] = f.images.readRegion(args{:}, MaxBytes=amount);
            t.assertTrue(ok, s.message); t.verifyEqual(v, data(2, 7));
            [v, ok, s] = f.images.readRegion(args{:}, MaxBytes=amount - 1);
            verifyFailure(t, v, ok, s, 'ResourceLimit');
            % The first frame exceeds the initial 64 KiB scan window.
            t.verifyWarning(@() f.images.readRegion(Rows=[1 1], Columns=[1 1], ...
                MemoryWarningBytes=100000), 'nfx:MemoryUsage');
            [v, ok, s] = f.images.readRegion(Rows=[5 5], Columns=[2 2]);
            verifyFailure(t, v, ok, s, 'MalformedFile');
            t.verifyEqual(s.offset, 847 + amount);
        end

        function checksWholePadBlockAndSkipsUnselectedEntropy(t, backend)
            [~, expected, original] = literalMaskedJPEG(12);
            path = fullfile(t.folder, 'mask.ntf');
            for k = 1:2
                stream = original;
                if k == 1
                    stream(12) = 25;
                else
                    starts = find(stream(1:end-1) == 255 & stream(2:end) == 218);
                    stream(starts(1) + 10) = 248;
                end
                putBytes(path, literalJPEG(12, IC='M5', Payload=stream));
                [file, ok, s] = nfx.File.read(path, Backend=backend);
                t.assertTrue(ok, s.message);
                im = file.images;
                t.verifyEqual(im.readRegion(Rows=[5 6], Columns=[1 2]), expected(5:6, 1:2));
                [v, ok, s] = im.readRegion(Rows=[3 3], Columns=[8 8]);
                verifyFailure(t, v, ok, s, 'MalformedFile');
                t.verifyEqual(s.offset, 847 + 44);
            end
        end
    end

    methods (Test, TestTags = {'NativeReader'})
        function malformedGatewayArguments(t)
            args = [7 11 1 1 4 6 12 double('B')];
            [~, ~, raw] = literalJPEG(12);
            [~, ~, ~, blocks] = literalJPEG(12);
            counts = cellfun(@numel, blocks);
            idx = [[0 cumsum(counts(1:3))]; counts; repmat([4; 6], 1, 4)];
            for r = {[0 1 1 1 0], [1 1 NaN 1 0], [1 1 1 12 0], [2 1 1 1 0], ...
                    [1 1 1 1 1], [1 1 1 1], sparse([1 1 1 1 0])}
                [v, code, ~, ~] = nfx.internal.readerMex( ...
                    'jpeg', raw, args, 77, idx, [0 0 4], r{1}, false(1, 0));
                t.verifyEmpty(v); t.verifyNotEqual(code, 'OK');
            end
            [v, code, ~, ~] = nfx.internal.readerMex( ...
                'jpeg', raw, args, 77, idx, [0 0 4], [1 1 1 1 0], true(1, 4));
            t.verifyEmpty(v); t.verifyEqual(code, 'InvalidInput');
        end
    end
end

function [bytes, status] = changeDuringRead(fid, failIO)
    filename = fopen(fid);
    other = fopen(filename, 'ab');
    cleanup = onCleanup(@() fclose(other));
    fwrite(other, uint8(0));
    clear cleanup
    if failIO, error('nfx:ReadShort', 'Injected short read.'); end
    bytes = uint8(44);
    status = nfx.internal.readStatus();
    status.code = 'MalformedFile'; status.offset = 5;
end

function compareChips(t, image, data, ranges)
    for k = 1:size(ranges, 1)
        r = ranges(k, 1:2); c = ranges(k, 3:4);
        expected = data(r(1):r(2), c(1):c(2), :, :);
        [v, ok, s] = image.readRegion(Rows=r, Columns=c, MaxPixels=numel(expected));
        t.assertTrue(ok, s.message);
        t.verifyEqual(v, expected);
        t.verifyFalse(s.pixels_complete);
        t.verifyFalse(image.pixelsLoaded);
        t.verifyEmpty(image.compression);
    end
end

function verifyFailure(t, v, ok, s, code)
    t.verifyFalse(ok); t.verifyEqual(s.code, code, s.message); t.verifyEmpty(v);
end
