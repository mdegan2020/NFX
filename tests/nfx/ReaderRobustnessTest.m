classdef ReaderRobustnessTest < NfxTest
    %ReaderRobustnessTest - Reproducible differential and boundary checks
    methods (Test)
        function directoryDiscriminatorsAndTruncations(t)
            source = literalReaderFile();
            path = fullfile(t.folder, 'negative.ntf');
            % Length fields, dimensional counts and tagged-extension sizes.
            positions = [343:379 380:404 404+[334:349 369:370 373 376 ...
                392:409 430:439]];
            for k = positions
                bytes = source;
                bytes(k) = uint8('X');
                verifyRejection(t, path, bytes);
            end
            for n = unique([0:17:843 341:344 354 359 361 403:405 841:843])
                verifyRejection(t, path, source(1:n));
            end
        end

        function clippedFramesHaveValidEnvelopeButFailDecode(t)
            path = fullfile(t.folder, 'clipped.ntf');
            [c5, ~, stream] = literalJPEG(12, RestartRows=2);
            [m5, ~, masked] = literalMaskedJPEG(14, Gap=5);
            for k = 1:2
                if k == 2, c5 = m5; stream = masked; end
                header = c5(1:end-numel(stream));
                for n = unique([1:16:numel(stream)-1 find(stream == 255) ...
                        numel(stream)-3:numel(stream)-1])
                    bytes = [header stream(1:n)];
                    bytes(343:354) = uint8(sprintf('%012d', numel(bytes)));
                    bytes(370:379) = uint8(sprintf('%010d', n));
                    verifyRejection(t, path, bytes, true);
                end
            end
        end

        function corruptOverflowMetadataFailsBeforeReadingPixels(t)
            [source, image] = fixtureFile();
            for k = 1:4, image = image + nfx.FREESA(60000); end
            source = nfx.File(header=source.header) + image;
            path = fullfile(t.folder, 'overflow.ntf');
            source.write(path);
            bytes = readBytes(path);
            starts = strfind(char(bytes), 'FREESA60000');
            t.assertNumElements(starts, 4);
            for start = starts
                damaged = bytes;
                damaged(start + (6:10)) = uint8('99999');
                verifyRejection(t, path, damaged, false);
            end
        end
    end

    methods (Test, TestTags = {'LargeData'})
        function predictiveCrops(t)
            path = fullfile(t.folder, 'predictive.ntf');
            stream = RandStream('mt19937ar', 'Seed', 63704);
            for k = 1:72
                [bytes, ref] = predictiveCase(stream, k);
                putBytes(path, bytes);
                [file, ok, status] = nfx.File.read(path);
                t.assertTrue(ok, status.message);
                image = file.images;
                [indexed, ok, s] = image.index();
                t.assertTrue(ok, s.message);
                [nr, nc, ~] = size(ref);
                for j = 1:9
                    rows = sort(randi(stream, nr, 1, 2));
                    cols = sort(randi(stream, nc, 1, 2));
                    if j == 1, rows = [nr nr]; cols = [nc nc]; end
                    if j == 2, rows = [1 nr]; cols = [1 nc]; end
                    expected = ref(rows(1):rows(2), cols(1):cols(2), :);
                    for mode = ["matlab" "auto"]
                        checkCrop(t, image, expected, rows, cols, 0, ...
                            {'Backend', mode, 'Threads', mod(j,7)+1});
                        checkCrop(t, indexed, expected, rows, cols, 0, ...
                            {'Backend', mode, 'Threads', mod(j,7)+1});
                    end
                end
                t.verifyFalse(image.pixelsLoaded);
            end
        end
    end

    methods (Test, TestTags = {'LargeData', 'OpenJPEG'})
        function multibandOverviewCrops(t)
            rng = RandStream('mt19937ar', 'Seed', 6935);
            path = fullfile(t.folder, 'wavelet.ntf');
            stored = fullfile(t.folder, 'plane.j2k');
            base = fixtureFile();
            modes = ["matlab" "auto"];
            if nfx.internal.hasOpenJPEGRegions(), modes(end+1) = "mex"; end
            for spec = {[1031 2077 5 16], [2099 1101 2 8], ...
                    [63 1041 10 8], [50 56 4 16]}
                shape = spec{1};
                nr = shape(1); nc = shape(2); bits = shape(4);
                type = sprintf('uint%d', bits);
                data = reshape(cast(mod(23*(1:prod(shape(1:3))), 2^bits), type), ...
                    shape(1:3));
                data(1:7:end) = randi(rng, 2^bits-1, 1, numel(data(1:7:end)), type);
                h = nfx.ImageHeader(iid1='BOUNDARY', idatim='20261214120000', ...
                    isclas='U', irep='MULTI', icat='MS');
                for format = ["NPJE" "EPJE"]
                    image = nfx.ImageSegment(data, header=h).compress( ...
                        getenv('NFX_OPENJPEG'), Profile=format);
                    putBytes(stored, image.compression.codestream);
                    file = nfx.File(header=base.header) + image;
                    file.write(path, Overwrite=true);
                    [f, ok, status] = nfx.File.read(path);
                    t.assertTrue(ok, status.message);
                    [indexed, ok, s] = f.images.index();
                    t.assertTrue(ok, s.message);
                    for level = 0:5
                        ref = data;
                        if level > 0, ref = imread(stored, ReductionLevel=level); end
                        y = min(1025, nr); x = min(1025, nc);
                        cases = [nr nr nc nc; y nr 1 min(nc,1027); ...
                            1 min(nr,1026) x nc; y nr x nc; ...
                            sort(randi(rng,nr,1,2)) sort(randi(rng,nc,1,2)); ...
                            2 min(nr,19) 3 min(nc,66); max(1,nr-26) nr max(1,nc-15) nc];
                        for rect = cases.'
                            a = ceil(rect / 2^level);
                            expected = ref(a(1):a(2), a(3):a(4), :);
                            for mode = modes
                                checkCrop(t, f.images, expected, rect(1:2).', ...
                                    rect(3:4).', level, {'JPEG2000Backend', mode});
                                checkCrop(t, indexed, expected, rect(1:2).', ...
                                    rect(3:4).', level, {'JPEG2000Backend', mode});
                            end
                        end
                    end
                    t.verifyFalse(f.images.pixelsLoaded);
                end
            end
        end
    end

    methods (Test, TestTags = {'OpenJPEG'})
        function affectedRawCliDimensions(t)
            data = repmat(uint8(mod(1:1037, 251)), 63, 1, 10);
            try
                % An upstream build that corrects the input guard is valid too.
                encoded = nfx.JPEG2000(data, getenv('NFX_OPENJPEG'));
                t.verifyNotEmpty(encoded.codestream);
            catch e
                t.verifyEqual(e.identifier, 'nfx:OpenJPEGRawLayout');
                t.verifySubstring(e.message, 'Backend="mex"');
            end
        end
    end

    methods (Test, TestTags = {'OpenJPEGMex'})
        function inMemoryIgnoresRawCliConstraint(t)
            data = repmat(uint8(mod(1:1037, 251)), 63, 1, 10);
            encoded = nfx.JPEG2000(data, Backend="mex");
            path = fullfile(t.folder, 'ten.j2k');
            putBytes(path, encoded.codestream);
            t.verifyEqual(imread(path), data);
        end
    end
end

function verifyRejection(t, path, bytes, validEnvelope)
    putBytes(path, bytes);
    if nargin == 4
        [file, ok, s] = nfx.File.read(path, MaxBytes=1000000, MaxPixels=1000000);
        t.assertEqual(ok, validEnvelope, s.message);
        if validEnvelope
            t.assertFalse(file.images(1).pixelsLoaded);
        else
            t.assertEmpty(file.images);
            t.assertEqual(s.code, 'MalformedFile', s.message);
        end
    end
    for mode = ["matlab" "auto"]
        [file, ok, s] = nfx.File.read(path, Backend=mode, readAll=true, ...
            MaxBytes=1000000, MaxPixels=1000000);
        t.assertFalse(ok, sprintf('Accepted %d bytes', numel(bytes)));
        t.assertEmpty(file.images);
        t.assertEqual(s.path, path);
        t.assertTrue(any(strcmp(s.code, {'MalformedFile', 'UnsupportedFeature'})), s.message);
        if mode == "matlab"
            original = s;
        else
            t.assertEqual(s.code, original.code);
            t.assertEqual(s.scope, original.scope);
            t.assertEqual(s.index, original.index);
        end
    end
end

function checkCrop(t, image, expected, rows, cols, level, args)
    [chip, ok, s] = image.readRegion(args{:}, Rows=rows, Columns=cols, ...
        Reduction=level, MaxPixels=numel(expected));
    t.assertTrue(ok, s.message);
    t.assertFalse(s.pixels_complete);
    t.assertEqual(chip, expected);
end

function [bytes, ref] = predictiveCase(stream, k)
    if k <= 16
        omit = find(bitget(k-1, 1:4));
        stored = setdiff(1:4, omit);
        pad = stored(1:2:end);
        [bytes, ref] = literalMaskedJPEG(12, Omit=omit, Pad=pad, ...
            TMR=~isempty(pad), Gap=mod(k,5)*17);
    elseif k <= 24
        [bytes, ref] = literalMaskedJPEG(8, Omit=[], Pad=unique([1 mod(k,4)+1]), ...
            BMR=false, Code=0, Bands=1+2*mod(k,2), Gap=k-16, Tight=mod(k,3)>0);
    elseif k <= 39
        bits = k-23; abpp = max(1,bits-2);
        [bytes, ref] = literalMaskedJPEG(bits, Justification='L', ...
            Abpp=abpp, Code=2^(bits-abpp), Gap=k);
    elseif k <= 48
        [bytes, ref] = literalMaskedJPEG(8, Omit=mod(k,4)+1, ...
            TMR=false, Code=[], Pad=[], Tight=mod(k,2)==1, Gap=k, Bands=3);
    else
        dims = randi(stream, [7 37], 1, 2);
        block = randi(stream, [1 9], 1, 2);
        bits = randi(stream, [2 16]);
        point = randi(stream, bits)-1;
        [bytes, ref] = literalJPEG(bits, Size=dims, Block=block, Tight=mod(k,2)==0, ...
            Point=point, Predictor=mod(k,7)+1, AppEveryBlock=mod(k,3)==2, ...
            RestartRows=mod(k,4));
    end
end
