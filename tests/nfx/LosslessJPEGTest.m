classdef LosslessJPEGTest < NfxTest
    properties (TestParameter)
        bits = num2cell(2:16)
        predictor = num2cell(1:7)
        backend = {'matlab', 'auto'}
        block = {[0 0], [0 6], [4 0], [4 6], [7 11], [1 1]}
        bad = {'soi','app','appLength','appMode','appGrid','appProcess', ...
            'appFlags','sof','precision','columns','sampling','dht','selector', ...
            'symbols','oversubscribed','restart','rstIndex','predictor', ...
            'point','component','truncated','missingEOI','extra','secondSOI'}
    end
    methods (Test)
        function exactStorage(t, bits)
            [bytes, expected, stream] = literalJPEG(bits, ...
                Predictor=1+mod(bits,7), RestartRows=2, Tight=mod(bits,2)==0);
            checkFile(t, bytes, expected, stream, bits, 'matlab');
        end

        function predictAndRestart(t, predictor, backend)
            [bytes, expected, stream] = literalJPEG(16, Block=[0 0], ...
                Size=[23 9], Predictor=predictor, Point=mod(predictor,3), RestartRows=2);
            image = checkFile(t, bytes, expected, stream, 16, backend);
            info = image.compression.info;
            t.verifyEqual(info.predictors, predictor);
            t.verifyEqual(info.pointTransforms, mod(predictor, 3));
            t.verifyEqual(info.restartIntervals, 18);
            t.verifyEqual(info.offsets, 0);
            t.verifyEqual(info.lengths, numel(stream));
        end

        function rgbBlocks(t, block, backend)
            [bytes, expected, stream, blocks] = literalJPEG(8, Bands=3, Block=block, ...
                RestartRows=1, AppEveryBlock=true);
            image = checkFile(t, bytes, expected, stream, 8, backend);
            t.verifyEqual(image.header.imode, 'P');
            t.verifyEqual(image.header.irepband, {'R', 'G', 'B'});
            t.verifyEqual([image.header.nppbv image.header.nppbh], block);
            lengths = cellfun(@numel, blocks);
            t.verifyEqual(image.compression.info.lengths, lengths);
            t.verifyEqual(image.compression.info.offsets, [0 cumsum(lengths(1:end-1))]);
        end

        function metadataAndBytePreservation(t)
            [bytes, expected, stream] = literalJPEG(12, Abpp=10, ...
                Justification='L', Comrat='01.0', Block=[0 0]);
            path = fullfile(t.folder, 'left.ntf'); putBytes(path, bytes);
            [file, ok, s] = nfx.File.read(path);
            t.assertTrue(ok, s.message); t.verifyFalse(s.pixels_complete);
            t.verifyFalse(file.images.pixelsLoaded);
            t.verifyEmpty(file.images.compression);
            t.verifyEqual(file.images.header.ic, 'C5');
            t.verifyEqual(file.images.header.abpp, 10);
            t.verifyEqual(file.images.data, expected);
            t.verifyFalse(file.images.pixelsLoaded);
            image = file.images;
            image.header.iid2 = 'Edited title';
            [image, ok, s] = image.read();
            t.assertTrue(ok, s.message);
            t.verifyEqual(image.header.iid2, 'Edited title');
            t.verifyEqual(image.header.comrat, '01.0');
            t.verifyEqual(image.compression.codestream, stream);
            changed = file.replaceImage(1, image + fixtureRPC());
            output = fullfile(t.folder, 'copy.ntf'); changed.write(output);
            [loaded, ok, s] = nfx.File.read(output, readAll=true);
            t.assertTrue(ok, s.message);
            t.verifyEqual(loaded.images.compression.codestream, stream);
            t.verifyEqual(loaded.images.data, expected);
            t.verifyEqual(loaded.images.tre_tags, 'RPC00B');
            nc = image.uncompress();
            t.verifyEmpty(nc.compression);
            t.verifyEqual(nc.data, expected);
            t.verifyEqual(nc.header.ic, 'NC');
            t.verifyEqual(nc.header.pjust, 'R');
            t.verifyEqual(nc.header.abpp, 12);
            t.verifyTrue(nc.validate().valid);
            replaced = file.images; replaced.data = expected;
            t.verifyEqual(replaced.header.pjust, 'R');
            t.verifyEqual(replaced.header.ic, 'NC');
            t.verifyTrue(replaced.validate().valid);
            t.verifyEqual(replaced.data, expected);
            t.verifyEqual([nc.header.nppbv nc.header.nppbh], size(expected));
            saved = fullfile(t.folder, 'images.mat');
            save(saved, 'file', 'image');
            restored = load(saved);
            t.verifyEqual(restored.file.images.data, expected);
            t.verifyEqual(restored.image.header.nppbh, 0);
            t.verifyEqual(restored.image.header.nppbv, 0);
            t.verifyTrue(restored.image.validate().valid);
            changed = image; changed.header.nppbh = 8;
            t.verifyFalse(changed.validate().valid);
            changed = image; changed.header.abpp = 11;
            t.verifyFalse(changed.validate().valid);
            changed = image; changed.data = zeros(size(expected), 'uint16');
            t.verifyEmpty(changed.compression);
            t.verifyEqual(changed.header.ic, 'NC');
            t.verifyTrue(changed.validate().valid);
        end

        function deferredLayoutValidationNeedsNoPixels(t)
            bytes = literalJPEG(12, Abpp=10);
            path = fullfile(t.folder, 'layout.ntf'); putBytes(path, bytes);
            [file, ok, s] = nfx.File.read(path, MaxPixels=1);
            t.assertTrue(ok, s.message);
            image = file.images;
            image.header.iid2 = 'Metadata edit';
            t.verifyTrue(image.validate().valid);
            for change = {'nppbh', 'nppbv', 'pjust', 'abpp'}
                copy = image;
                if strcmp(change{1}, 'pjust')
                    copy.header.pjust = 'L';
                else
                    copy.header.(change{1}) = 8;
                end
                report = copy.validate();
                t.verifyFalse(report.valid);
                t.verifyTrue(any(strcmp({report.issues.id}, 'LosslessJPEGSnapshot')));
                t.verifyFalse(copy.pixelsLoaded);
            end
        end

        function limitsAndUnavailableBackend(t)
            [bytes, expected, stream] = literalJPEG(12);
            path = fullfile(t.folder, 'bounded.ntf'); putBytes(path, bytes);
            [file, ok, s] = nfx.File.read(path, MaxPixels=1, Backend="native");
            t.assertTrue(ok, s.message);
            [~, ok, s] = file.readAll();
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            [~, ok, s] = file.images.read(MaxPixels=numel(expected), MaxBytes=numel(stream)-1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            [~, ok, s] = file.images.read(MaxPixels=numel(expected));
            t.verifyEqual(ok, nfx.internal.hasNativeReader());
            if ~ok, t.verifyEqual(s.code, 'MissingDependency'); end
            [loaded, ok, s] = file.readAll(MaxPixels=numel(expected), Backend="matlab");
            t.assertTrue(ok, s.message);
            t.verifyEqual(loaded.images.data, expected);
            [retained, ~, samples] = nfx.internal.imageReadMemory(loaded.images, []);
            t.verifyEqual(samples, numel(expected));
            t.verifyEqual(retained, samples * 2 + numel(stream) + 4 * 40);
            [estimate, workspace] = nfx.internal.imageReadMemory(file.images, 1);
            t.verifyEqual(estimate, retained);
            t.verifyGreaterThanOrEqual(workspace, numel(stream) + 4 * 32 + 4 * 6 * 2);
        end

        function checkedInMemory(t)
            [data, expected, stream] = literalJPEG(16);
            [file, ok, s] = nfx.internal.FileReader.readBytes(data);
            t.assertTrue(ok, s.message);
            t.verifyEqual(file.images.data, expected);
            t.verifyEqual(file.images.compression.codestream, stream);
            [~, ok, s] = nfx.internal.FileReader.readBytes(data, numel(expected) - 1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
        end

        function malformedBlockIsAtomic(t, bad)
            [~, ~, stream, blocks] = literalJPEG(12, RestartRows=2);
            data = corrupt(stream, blocks, bad);
            bytes = literalJPEG(12, Payload=data);
            path = fullfile(t.folder, 'damaged.ntf'); putBytes(path, bytes);
            [file, ok, s] = nfx.File.read(path);
            t.assertTrue(ok, s.message);
            for choice = ["matlab" "auto"]
                [copy, ok, s] = file.readAll(Backend=choice);
                t.verifyFalse(ok, bad);
                t.verifyFalse(copy.images.pixelsLoaded);
                t.verifyFalse(s.pixels_complete);
                t.verifyTrue(any(strcmp(s.code, {'MalformedFile', 'UnsupportedFeature'})));
                t.verifyEqual(s.index, 1);
                t.verifyGreaterThanOrEqual(s.offset, numel(bytes)-numel(data));
                if strcmp(bad, 'secondSOI')
                    t.verifyEqual(s.offset, numel(bytes)-numel(data)+numel(blocks{1}));
                end
            end
            output = fullfile(t.folder, 'unwritten.ntf');
            t.verifyError(@() file.write(output), 'nfx:ReadPixels');
            t.verifyFalse(isfile(output));
        end

        function damagedEntropyIsRejected(t, backend)
            [~, ~, stream] = literalJPEG(8, Size=[1 1], Block=[1 1], Pixels=uint8(128));
            % One zero residual followed by three fill bits. These variants
            % add bytes, clear fill bits or wrap a residual outside 8 bits.
            t.verifyEqual(stream(end-2), uint8(7));
            path = fullfile(t.folder, 'entropy.ntf');
            for tail = {[7 131], [7 0 255 0], 0, 135, 248, 1, [71 255 0]}
                data = [stream(1:end-3) uint8(tail{1}) stream(end-1:end)];
                putBytes(path, literalJPEG(8, Size=[1 1], Block=[1 1], Payload=data));
                [~, ok, s] = nfx.File.read(path, readAll=true, Backend=backend);
                t.verifyFalse(ok);
                t.verifyEqual(s.code, 'MalformedFile');
            end
        end

        function fullWidthFrameUsesMatlab(t)
            % The SOF3 dimension field extends beyond libjpeg's 65,500.
            % Each residual for this constant image is five zero bits.
            [~, ~, stream] = literalJPEG(8, Size=[1 1], Block=[0 0], Pixels=uint8(128));
            sof = start(stream, 195);
            stream(sof + (7:8)) = 255;
            stream = [stream(1:end-3) zeros(1, 40959, 'uint8') uint8(31) stream(end-1:end)];
            bytes = literalJPEG(8, Size=[1 65535], Block=[0 0], Payload=stream);
            bytes(10:11) = uint8('06');
            checkFile(t, bytes, repmat(uint8(128), 1, 65535), stream, 8, 'auto');
            if nfx.internal.hasNativeReader()
                [~, ok, s] = nfx.File.read(fullfile(t.folder, 'jpeg.ntf'), ...
                    readAll=true, Backend="native");
                t.verifyFalse(ok); t.verifyEqual(s.code, 'UnsupportedFeature');
            end
            bytes(404 + (342:349)) = uint8('00065536');
            path = fullfile(t.folder, 'wide.ntf'); putBytes(path, bytes);
            [~, ok, s] = nfx.File.read(path);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'MalformedFile');
        end

        function subheaderErrors(t)
            [bytes, ~, payload] = literalJPEG(12);
            path = fullfile(t.folder, 'bad.ntf');
            for k = [376 395 396 412]
                changed = bytes;
                switch k
                    case 376, value = '00.1';
                    case 395, value = 'P';
                    case 396, value = '0003';
                    case 412, value = '17';
                end
                changed(404 + k - 1 + (1:numel(value))) = uint8(value);
                putBytes(path, changed);
                [~, ok, s] = nfx.File.read(path);
                t.verifyFalse(ok);
                t.verifyTrue(any(strcmp(s.code, {'MalformedFile', 'UnsupportedFeature'})));
            end
            putBytes(path, literalJPEG(12, Abpp=3, Payload=payload));
            [~, ok, s] = nfx.File.read(path, readAll=true);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'MalformedFile');
        end
    end
    methods (Test, TestTags = {'NativeReader'})
        function nativePrecisions(t, bits)
            [bytes, expected, stream] = literalJPEG(bits, ...
                Predictor=1+mod(bits,7), RestartRows=2, Tight=mod(bits,2)==0);
            checkFile(t, bytes, expected, stream, bits, 'native');
        end

        function directGatewayChecks(t)
            [~, ~, stream] = literalJPEG(16, Block=[0 0]);
            args = [7 11 1 1 7 11 16 double('B')];
            directory = [0; numel(stream); 7; 11];
            for value = {[], single(directory), [directory directory], ...
                    directory.', [NaN; 1; 1; 1], [0; numel(stream); 6; 11], ...
                    [1; numel(stream); 7; 11]}
                [pixels, code, ~, ~] = nfx.internal.readerMex( ...
                    'jpeg', stream, args, 77, value{1}, [0 0 1]);
                t.verifyEmpty(pixels);
                t.verifyNotEqual(code, 'OK');
            end
            [pixels, code, ~, ~] = nfx.internal.readerMex( ...
                'jpeg', stream, args, 76, directory, [0 0 1]);
            t.verifyEmpty(pixels); t.verifyEqual(code, 'ResourceLimit');
        end
    end
end

function image = checkFile(t, bytes, expected, stream, bits, backend)
    path = fullfile(t.folder, 'jpeg.ntf'); putBytes(path, bytes);
    [file, ok, s] = nfx.File.read(path, Backend=backend, readAll=true);
    t.assertTrue(ok, s.message); t.verifyTrue(s.pixels_complete);
    image = file.images;
    t.verifyEqual(image.header.ic, 'C5');
    t.verifyEqual(image.header.nbpp, bits);
    t.verifyEqual(image.data, expected);
    t.verifyClass(image.compression, 'nfx.LosslessJPEG');
    t.verifyEqual(image.compression.codestream, stream);
    copy = fullfile(t.folder, 'copy.ntf'); file.write(copy);
    t.verifyEqual(readBytes(copy), bytes);
end

function payload = corrupt(payload, blocks, issue)
    sof = start(payload, 195); dht = start(payload, 196);
    dri = start(payload, 221); sos = start(payload, 218);
    switch issue
        case 'soi', payload(1) = 0;
        case 'app', payload(4) = 231;
        case 'appLength', payload(6) = 24;
        case 'appMode', payload(14) = 'P';
        case 'appGrid', payload(16) = 10;
        case 'appProcess', payload(22) = 1;
        case 'appFlags', payload(29) = 1;
        case 'sof', payload(sof+1) = 192;
        case 'precision', payload(sof+4) = 10;
        case 'columns', payload(sof+8) = 5;
        case 'sampling', payload(sof+11) = 33;
        case 'dht', payload(dht+3) = 22;
        case 'selector', payload(dht+4) = 4;
        case 'symbols', payload(dht+21) = 17;
        case 'oversubscribed', payload(dht+5) = 2;
        case 'restart', payload(dri+5) = 11;
        case 'rstIndex', payload(start(payload,208)+1) = 211;
        case 'predictor', payload(sos+7) = 0;
        case 'point', payload(sos+9) = 12;
        case 'component', payload(sos+5) = 2;
        case 'truncated', payload = payload(1:sos+7);
        case 'missingEOI', payload(end) = [];
        case 'extra', payload(end+1) = 0;
        case 'secondSOI', payload(numel(blocks{1})+1) = 0;
    end
end

function pos = start(payload, marker)
    pos = find(payload(1:end-1) == 255 & payload(2:end) == marker, 1);
end
