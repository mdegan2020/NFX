classdef (TestTags = {'NativeReader', 'OpenJPEG'}) NativeWaveletTest < NfxTest
    properties
        original
        streams = {}
        samples
    end
    properties (TestParameter)
        threads = {1, 2, 4, 8}
        damage = {'header', 'entropy', 'mixed', 'metadata'}
    end
    methods (TestClassSetup)
        function createMixedFile(t)
            t.assertTrue(nfx.internal.hasNativeReader(), 'Run buildNativeReader.');
            encoder = getenv('NFX_OPENJPEG');
            t.assertTrue(isfile(encoder));
            base = fixtureFile();
            file = nfx.File(header=base.header);
            t.samples = 0;
            rows = [47 1025 32 1033 49];
            cols = [2051 43 35 1031 71];
            bands = [3 1 1 1 5];
            reps = {'RGB', 'MONO', 'MONO', 'MONO', 'MULTI'};
            categories = {'VIS', 'VIS', 'VIS', 'VIS', 'MS'};
            types = {'uint8', 'uint16', 'uint8', 'uint16', 'uint16'};
            profiles = {'NPJE', 'EPJE', 'NPJE', 'EPJE', 'NPJE'};
            for k = 1:5
                shape = [rows(k), cols(k), bands(k)];
                limit = double(intmax(types{k})) + 1;
                values = mod((0:prod(shape) - 1) * 113 + 991 * k, limit);
                pixels = reshape(cast(values, types{k}), shape);
                h = nfx.ImageHeader(iid1=sprintf('WAVE%03d', k), ...
                    isclas='U', idatim='20261014120000', ...
                    irep=reps{k}, icat=categories{k});
                image = nfx.ImageSegment(pixels, header=h).compress( ...
                    encoder, Profile=profiles{k});
                file = file + image;
                t.samples = t.samples + numel(pixels);
                t.streams{k} = image.compression.codestream;
            end
            t.original = file;
        end
    end
    methods (Test)
        function mixedReadsAreExactAndRetainSnapshots(t, threads)
            path = fullfile(t.folder, 'source.ntf');
            t.original.write(path);
            [source, ok, s] = nfx.File.read(path, Backend="native", Threads=threads);
            t.assertTrue(ok, s.message);
            [partial, ok, s] = source.readSegment([5 3 2 1], MaxPixels=t.samples);
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.pixels_complete);
            t.verifyEqual([partial.images.pixelsLoaded], logical([1 1 1 0 1]));
            [copy, ok, s] = partial.readAll();
            t.assertTrue(ok, s.message);
            t.verifyTrue(s.pixels_complete);
            t.verifyFalse(any([source.images.pixelsLoaded]));
            for k = 1:numel(t.streams)
                t.verifyEqual(copy.images(k).data, t.original.images(k).data);
                t.verifyEqual(copy.images(k).compression.codestream, t.streams{k});
            end
            reencoded = fullfile(t.folder, 'copy.ntf');
            copy.write(reencoded);
            t.verifyEqual(readBytes(reencoded), readBytes(path));
        end

        function directDecoderAndBatchAgree(t, threads)
            [pixels, code, msg, ~, member] = nfx.internal.readerMex( ...
                'j2k', t.streams, t.samples, threads);
            t.assertEqual(code, 'OK', msg);
            t.verifyEqual(member, 0);
            for k = 1:numel(pixels)
                t.verifyEqual(pixels{k}, t.original.images(k).data);
                decoded = nfx.JPEG2000.decode(t.streams{k}, ...
                    Backend="native", Threads=threads);
                t.verifyEqual(decoded, pixels{k});
            end
        end

        function noPartialResultsForBadMember(t, damage)
            path = fullfile(t.folder, 'bad.ntf');
            t.original.write(path);
            data = readBytes(path);
            idx = nfx.internal.indexNITF(data);
            offsets = [idx.images.location];
            for k = [2 4]
                stream = t.streams{k};
                if strcmp(damage, 'metadata') && k == 4, continue; end
                if strcmp(damage, 'header') || (strcmp(damage, 'mixed') && k == 2)
                    stream(1) = 0;
                else
                    part = t.original.images(k).compression.info.parts(1);
                    stream(part.data_first:part.last) = 255;
                    nfx.JPEG2000.inspect(stream, 'EPJE');
                end
                data(offsets(k).dataOffset + (1:numel(stream))) = stream;
            end
            putBytes(path, data);
            [file, ok, s] = nfx.File.read(path, Backend="native", Threads=8);
            t.assertTrue(ok, s.message);
            if strcmp(damage, 'metadata')
                image = file.images(4);
                image.header.pjust = 'L';
                file = file.replaceImage(4, image);
            end
            for n = [1 8]
                [copy, ok, s] = file.readSegment([5 4 2 1], Threads=n);
                t.verifyFalse(ok);
                t.verifyEqual(s.code, 'MalformedFile');
                t.verifyEqual(s.index, 4);
                t.verifyEqual(s.path, path);
                t.verifyEqual(s.offset, offsets(4).dataOffset);
                t.verifyFalse(s.pixels_complete);
                t.verifyFalse(any([copy.images.pixelsLoaded]));
            end
        end

        function concurrentTilesAcrossSegments(t)
            order = [4 2 4 2];
            batch = t.streams(order);
            [outputs, code, msg, ~, member] = nfx.internal.readerMex( ...
                'j2k', batch, flintmax, 4);
            t.assertEqual(code, 'OK', msg);
            t.verifyEqual(member, 0);
            for k = 1:numel(order)
                t.verifyEqual(outputs{k}, t.original.images(order(k)).data);
            end
            part = t.original.images(2).compression.info.parts(1);
            batch{2}(part.data_first:part.last) = 255;
            batch{4} = batch{2};
            [outputs, code, ~, ~, member] = nfx.internal.readerMex( ...
                'j2k', batch, flintmax, 4);
            t.verifyEqual(code, 'MalformedFile');
            t.verifyEqual(member, 2);
            t.verifyEmpty(outputs);
        end

        function preflightChecksAllOutputsAndOptions(t)
            [pixels, code, ~, ~, k] = nfx.internal.readerMex( ...
                'j2k', t.streams, t.samples - 1, 4);
            t.verifyEqual(code, 'ResourceLimit');
            t.verifyEmpty(pixels);
            t.verifyEqual(k, 5);
            bad = t.streams;
            bad{3} = single(bad{3});
            [pixels, code, ~, ~, k] = nfx.internal.readerMex('j2k', bad, t.samples, 4);
            t.verifyEqual(code, 'InvalidInput');
            t.verifyEmpty(pixels);
            t.verifyEqual(k, 3);
            for value = {cell(1, 0), cell(1, 1000), t.streams.', t.streams{1}.'}
                [pixels, code, ~, ~] = nfx.internal.readerMex('j2k', value{1}, flintmax, 1);
                t.verifyEqual(code, 'InvalidInput');
                t.verifyEmpty(pixels);
            end
            [~, code, ~, ~] = nfx.internal.readerMex('j2k', t.streams, t.samples, 0);
            t.verifyEqual(code, 'InvalidInput');
        end

        function groupOnlyCompatibleDeferredImages(t)
            path = fullfile(t.folder, 'group.ntf');
            t.original.write(path);
            file = nfx.File.read(path, Backend='matlab');
            file = file.readSegment(3);
            decoder = nfx.internal.readerOptions(struct('Backend', 'native', 'Threads', 2));
            t.verifyEqual(nfx.internal.readGroups(file.images, 1:5, decoder), ...
                {[1 2], 3, [4 5]});
            t.verifyEqual(nfx.internal.readGroups(file.images, [4 2 1 5 3], decoder), ...
                {[4 2], [1 5], 3});
            choices = repmat(decoder, 1, 5);
            choices(2).jpeg2000Threads = 4;
            choices(4).jpeg2000Backend = 'matlab';
            t.verifyEqual(nfx.internal.readGroups(file.images, 1:5, choices), ...
                {1, 2, 3, 4, 5});
            [copy, ok, s] = file.readAll(Backend='native', Threads=2);
            t.assertTrue(ok, s.message);
            t.verifyTrue(all([copy.images.pixelsLoaded]));
            [copy, ok, s] = file.readAll(MaxPixels=t.samples - 1, Backend='native');
            t.verifyFalse(ok);
            t.verifyEqual(s.code, 'ResourceLimit');
            t.verifyEqual([copy.images.pixelsLoaded], logical([0 0 1 0 0]));
        end

        function incompatibleImagesAndChangedSources(t)
            first = fullfile(t.folder, 'first.ntf');
            second = fullfile(t.folder, 'second.ntf');
            t.original.write(first);
            t.original.write(second);
            a = nfx.File.read(first, Backend='native');
            b = nfx.File.read(second, Backend='native');
            base = fixtureFile();
            source = nfx.File(header=base.header) + a.images(1) + ...
                base.images(1) + a.images(2) + b.images(3);
            [copy, ok, s] = source.readAll();
            t.assertTrue(ok, s.message);
            t.verifyEqual(copy.images(2).data, base.images.data);
            t.verifyEqual(copy.images(4).data, t.original.images(3).data);
            putBytes(second, uint8(0));
            [copy, ok, s] = source.readAll();
            t.verifyFalse(ok);
            t.verifyEqual(s.code, 'SourceChanged');
            t.verifyEqual(s.index, 4);
            t.verifyEqual(s.path, second);
            t.verifyEqual([copy.images.pixelsLoaded], [false true false false]);
        end

        function workspaceUsesTileDimensions(t)
            dims = [5000 15000 3];
            t.verifyEqual(nfx.internal.waveletMemory(dims, true), 8 * 1024^2 * 3);
            t.verifyEqual(nfx.internal.waveletMemory(dims, false), 4 * prod(dims));
            t.verifyEqual(nfx.internal.waveletMemory([37 1025 1], true), 8 * 37 * 1024);
            mono = repmat([5000 15000 1], 5, 1);
            t.verifyEqual(nfx.internal.waveletMemory(mono, true, 8), 8 * 8 * 1024^2);
            t.verifyEqual(nfx.internal.waveletMemory(mono(1, :), true, 4), 4 * 8 * 1024^2);
            t.verifyEqual(nfx.internal.waveletBackend('auto'), 'native');
            t.verifyEqual(nfx.internal.waveletBackend('mex'), 'mex');
        end
    end
end
