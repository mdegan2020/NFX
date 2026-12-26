classdef MaskedJPEGTest < NfxTest
    properties (TestParameter)
        backend = {'matlab', 'auto'}
        precision = {2, 7, 8, 9, 12, 14, 16}
        damage = {'short','offset','length','bmr','tmr','absent', ...
            'code','unused','omit','first','position','pad','extra','truncated'}
    end
    methods (Test)
        function masksAndPadding(t, backend, precision)
            for just = 'RL'
                fill = 2 ^ precision - 1;
                [bytes, pixels, stream, expected, offsets] = literalMaskedJPEG( ...
                    precision, Justification=just, Code=fill, Gap=3);
                image = verifyImage(t, backend, bytes, pixels, stream, expected);
                spec = image.compression.info;
                mask = spec.mask;
                t.verifyEqual(mask.tpxcd, fill);
                t.verifyEqual(mask.tpxcdlnth, precision);
                t.verifyEqual(mask.bmr, offsets);
                t.verifyEqual(mask.omitted, [true false false true]);
                t.verifyEqual(mask.hasPad, [false true false false]);
                t.verifyEqual(mask.imdatoff, 45 + ceil(precision / 8));
                t.verifyEqual(spec.offsets(2:3), mask.imdatoff + offsets(2:3));
                t.verifyEqual(spec.lengths([1 4]), [0 0]);
                t.verifyTrue(all(isnan(spec.offsets([1 4]))));
            end
        end

        function tableVariants(t, backend)
            for args = {{'Omit', [], 'BMR', false, 'Code', 0, 'Pad', [1 3]}, ...
                    {'Omit', 1:4, 'TMR', false, 'Code', [], 'Pad', []}, ...
                    {'Omit', [2 3], 'TMR', false, 'Code', [], 'Pad', []}, ...
                    {'Omit', [2 3], 'TMR', false, 'Code', 127, 'Pad', []}, ...
                    {'Omit', [], 'TMR', false, 'Code', [], 'Pad', []}, ...
                    {'Omit', 3, 'Pad', [2 4], 'Code', 0, 'Bands', 3, 'Tight', false}}
                [bytes, pixels, stream, pads] = literalMaskedJPEG(8, args{1}{:});
                image = verifyImage(t, backend, bytes, pixels, stream, pads);
                unmasked = image.uncompress();
                t.verifyEqual(unmasked.header.ic, 'NC');
                t.verifyEqual(unmasked.data, pixels);
                t.verifyEmpty(unmasked.compression);
            end
        end

        function deferredAndLimits(t)
            [bytes, pixels, stream, pads] = literalMaskedJPEG(12, ...
                Abpp=10, Justification='L', Code=1020);
            filename = fullfile(t.folder, 'mask.ntf'); putBytes(filename, bytes);
            [file, ok, s] = nfx.File.read(filename, MaxPixels=1);
            t.assertTrue(ok, s.message);
            t.verifyFalse(file.images.pixelsLoaded);
            t.verifyEmpty(file.images.compression);
            t.verifyEqual(file.images.header.ic, 'M5');
            [~, ok, s] = file.readAll();
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            [~, ok, s] = file.images.read(MaxPixels=77, MaxBytes=numel(stream)-1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            [image, ok, s] = file.images.read(MaxPixels=77, MaxBytes=numel(stream));
            t.assertTrue(ok, s.message);
            t.verifyEqual(image.data, pixels);
            t.verifyEqual(image.padMask(), pads);
            t.verifyEqual(image.compression.info.mask.tpxcd, 1020);
            t.verifyFalse(file.images.pixelsLoaded);
            t.verifyError(@() file.images.padMask(), 'nfx:ReadPixels');
            [source, ok, s] = nfx.File.read(filename);
            t.assertTrue(ok, s.message);
            t.verifyEqual(source.images.padMask(), pads);
            t.verifyFalse(source.images.pixelsLoaded);
            image.header.iid2 = 'Edited title';
            updated = file.replaceImage(1, image + fixtureRPC());
            output = fullfile(t.folder, 'edited.ntf'); updated.write(output);
            [copy, ok, s] = nfx.File.read(output, readAll=true);
            t.assertTrue(ok, s.message);
            t.verifyEqual(copy.images.compression.codestream, stream);
            t.verifyEqual(copy.images.padMask(), pads);
            image.data = pixels;
            t.verifyEqual(image.header.ic, 'NC');
            t.verifyTrue(image.validate().valid);
            t.verifyEqual(image.padMask(), false(7, 11));
        end

        function noPadFlagDoesNotMisclassifyZeros(t, backend)
            [bytes, expected, ~, pads] = literalMaskedJPEG(8, ...
                Code=0, Omit=4, Pad=3);
            path = fullfile(t.folder, 'zero.ntf'); putBytes(path, bytes);
            [file, ok, s] = nfx.File.read(path, Backend=backend, readAll=true);
            t.assertTrue(ok, s.message);
            t.verifyEqual(file.images.data, expected);
            t.verifyEqual(file.images.data(1), uint8(0));
            t.verifyFalse(pads(1));
            t.verifyEqual(file.images.padMask(), pads);
            [restored, ok, s] = nfx.internal.FileReader.readBytes(bytes);
            t.assertTrue(ok, s.message);
            t.verifyEqual(restored.images.padMask(), pads);
        end

        function nonByteAlignedCodeRequiresZeroFill(t)
            [~, ~, payload] = literalMaskedJPEG(12, Justification='L', Code=128);
            payload(12) = 1;
            bytes = literalJPEG(12, IC='M5', Justification='L', Payload=payload);
            [~, ok, s] = nfx.internal.FileReader.readBytes(bytes);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'MalformedFile');
        end

        function emptyOrIncorrectPadRecords(t, backend)
            [~, ~, original] = literalMaskedJPEG(12);
            path = fullfile(t.folder, 'invalid-pads.ntf');
            for k = 1:2
                data = original;
                if k == 1, data(12) = 25; else, data(29:44) = 255; end
                putBytes(path, literalJPEG(12, IC='M5', Payload=data));
                [file, ok, s] = nfx.File.read(path, Backend=backend);
                t.assertTrue(ok, s.message);
                [copy, ok, s] = file.readAll();
                t.verifyFalse(ok); t.verifyFalse(s.pixels_complete);
                t.verifyFalse(copy.images.pixelsLoaded);
                t.verifyEqual(s.code, 'MalformedFile');
                if k == 1, t.verifyEqual(s.offset, 847 + 44); end
            end
        end

        function deferredMaskChecksSizeWithoutDecodingC5(t)
            path = fullfile(t.folder, 'plain.ntf');
            putBytes(path, literalJPEG(12, Payload=uint8(1)));
            [file, ok, s] = nfx.File.read(path, MaxPixels=1);
            t.assertTrue(ok, s.message);
            image = file.images;
            t.verifyError(@() image.padMask(), 'nfx:ReadPixels');
            t.verifyError(@() image.padMask(MaxPixels=0), 'nfx:InvalidInput');
            t.verifyEqual(image.padMask(MaxPixels=77), false(7, 11));
            t.verifyWarning(@() image.padMask(MaxPixels=77, ...
                MemoryWarningBytes=76), 'nfx:MemoryUsage');
            t.verifyFalse(image.pixelsLoaded);
        end

        function memoryAccountsForBothDirectoriesAndEachWorker(t)
            path = fullfile(t.folder, 'workspace.ntf');
            putBytes(path, literalMaskedJPEG(12));
            [file, ok, s] = nfx.File.read(path);
            t.assertTrue(ok, s.message);
            image = file.images; bytes = image.li;
            opts = nfx.internal.readerDefaults(); opts.backend = 'matlab';
            [retained, workspace] = nfx.internal.imageReadMemory(image, 1, opts);
            t.verifyEqual(retained, bytes + 154 + 4 * 58);
            t.verifyEqual(workspace, bytes + 154 + 4 * 32 + 48);
            opts.backend = 'native';
            for n = [1 2 32]
                opts.threads = n;
                [~, workspace] = nfx.internal.imageReadMemory(image, 1, opts);
                t.verifyEqual(workspace, bytes + 154 + 4 * 64 + min(n, 4) * 48);
            end
        end

        function invalidRecords(t, damage)
            [~, ~, data] = literalMaskedJPEG(12);
            switch damage
                case 'short', data = data(1:9);
                case 'offset', data(4) = 43;
                case 'length', data(1) = 1;
                case 'bmr', data(6) = 2;
                case 'tmr', data(8) = 2;
                case 'absent', data([6 8 10]) = 0;
                case 'code', data(10) = 8;
                case 'unused', data(11) = 16;
                case 'omit', data(29:32) = 0;
                case 'first', data(20) = 1;
                case 'position', data(21:24) = 0;
                case 'pad', data(36) = 1;
                case 'extra', data(end + 1) = 0;
                case 'truncated', data(end) = [];
            end
            path = fullfile(t.folder, 'broken.ntf');
            putBytes(path, literalJPEG(12, IC='M5', Payload=data));
            [file, ok, s] = nfx.File.read(path);
            t.assertTrue(ok, s.message);
            for mode = ["matlab" "auto"]
                [result, ok, s] = file.readAll(Backend=mode);
                t.verifyFalse(ok); t.verifyFalse(result.images.pixelsLoaded);
                t.verifyEqual(s.code, 'MalformedFile');
                t.verifyEqual(s.index, 1); t.verifyGreaterThanOrEqual(s.offset, 847);
            end
        end
    end
    methods (Test, TestTags = {'NativeReader'})
        function nativeBlocks(t, precision)
            [bytes, pixels, stream, pads] = literalMaskedJPEG(precision, Code=1);
            verifyImage(t, 'native', bytes, pixels, stream, pads);
        end

        function nativeOptionsAndOffsets(t)
            [bytes, expected, stream, ~, offsets] = literalMaskedJPEG(12);
            filename = fullfile(t.folder, 'parallel.ntf'); putBytes(filename, bytes);
            [file, ok, s] = nfx.File.read(filename, Backend="native");
            t.assertTrue(ok, s.message);
            for n = [1 2 4 1000000]
                [copy, ok, s] = file.readAll(Threads=n);
                t.assertTrue(ok, s.message);
                t.verifyEqual(copy.images.data, expected);
            end
            info = copy.images.compression.info;
            directory = [0 44 44+offsets(3) 0; info.lengths; 0 4 3 0; 0 5 6 0];
            args = [7 11 1 1 4 6 12 double('B')];
            actual = nfx.internal.readerMex('jpeg', stream, args, 77, ...
                directory, [44 23 4]);
            t.verifyEqual(actual, expected);
            for options = {[0 0 4], [44 4096 1], [44 0 0], [44 23 Inf], ...
                    [44 23 1.5], [45 0 1], [44 0], [44 0 2^31]}
                [pixels, code, ~, ~] = nfx.internal.readerMex( ...
                    'jpeg', stream, args, 77, directory, options{1});
                t.verifyEmpty(pixels); t.verifyNotEqual(code, 'OK');
            end
            % Both stored scans have an invalid first Huffman prefix.
            starts = find(stream(1:end-1) == 255 & stream(2:end) == 218);
            stream(starts + 10) = 248;
            putBytes(filename, literalJPEG(12, IC='M5', Payload=stream));
            for n = [1 2 4]
                [file, ok, s] = nfx.File.read(filename, Backend="native", Threads=n);
                t.assertTrue(ok, s.message);
                [copy, ok, s] = file.readAll();
                t.verifyFalse(ok); t.verifyFalse(copy.images.pixelsLoaded);
                t.verifyEqual(s.code, 'MalformedFile'); t.verifyEqual(s.offset, 847 + 44);
            end
        end
    end
end

function image = verifyImage(t, backend, bytes, pixels, stream, pads)
    path = fullfile(t.folder, 'masked.ntf'); putBytes(path, bytes);
    [file, ok, s] = nfx.File.read(path, readAll=true, Threads=8, Backend=backend);
    t.assertTrue(ok, s.message); image = file.images;
    t.verifyEqual(image.data, pixels);
    t.verifyEqual(image.compression.codestream, stream);
    t.verifyEqual(image.compression.profile, 'M5');
    t.verifyEqual(image.header.ic, 'M5');
    t.verifyEqual(image.padMask(), pads);
    t.verifyEqual(image.li, numel(stream));
    out = fullfile(t.folder, 'replay.ntf'); file.write(out, Overwrite=true);
    t.verifyEqual(readBytes(out), bytes);
end
