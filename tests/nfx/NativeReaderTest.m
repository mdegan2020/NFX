classdef NativeReaderTest < NfxTest
    properties (TestParameter)
        badBackend = {'mex', '', 'Native', ["auto" "native"], missing, [], 1}
        badThreads = {0, -1, NaN, Inf, [1 2], uint8(1), true, 1.5, 2^31, sparse(1)}
        shape = {[1 1 1 1], [5 7 1 1], [5 7 3 1], [5 7 10 1], ...
            [5 7 1 3], [5 7 3 3], [17 67 5 1]}
        type = {'uint8', 'uint16'}
    end
    methods (Test)
        function invalidBackendIsReportedAtEveryLevel(t, badBackend)
            [~, ok, s] = nfx.File.read('missing', Backend=badBackend);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
            [~, ok, s] = nfx.File().readAll(Backend=badBackend);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
            [~, ok, s] = nfx.ImageSegment().read(Backend=badBackend);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
            [~, ok, s] = nfx.MIECollection.read('missing', Backend=badBackend);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
        end

        function invalidThreadCountsAreNotCoerced(t, badThreads)
            [~, ok, s] = nfx.File.read('missing', Threads=badThreads);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
            [~, ok, s] = nfx.File().readSegment([], Threads=badThreads);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
            [~, ok, s] = nfx.ImageSegment().read(Threads=badThreads);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
            [~, ok, s] = nfx.MIECollection.read('missing', Threads=badThreads);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'InvalidInput');
        end

        function perCallOverridesTakePrecedence(t)
            [opts, ok] = nfx.internal.readerOptions(struct( ...
                'Backend', "native", 'Threads', 8, ...
                'JPEG2000Backend', "matlab", 'JPEG2000Threads', 2));
            t.assertTrue(ok);
            t.verifyEqual(opts.backend, 'native'); t.verifyEqual(opts.threads, 8);
            t.verifyEqual(opts.jpeg2000Backend, 'matlab');
            t.verifyEqual(opts.jpeg2000Threads, 2);
            next = nfx.internal.readerOptions(struct('Backend', 'native'), opts);
            t.verifyEqual(next.jpeg2000Backend, 'native');
            t.verifyEqual(next.jpeg2000Threads, 2);
            next = nfx.internal.readerOptions(struct('Threads', 7), next);
            t.verifyEqual(next.jpeg2000Threads, 7);
            t.verifyEqual(next.threads, 7);
        end

        function deferredAndMissingBinary(t)
            path = fullfile(t.folder, 'literal.ntf');
            putBytes(path, literalReaderFile());
            [file, ok, s] = nfx.File.read(path, Backend="native", Threads=2);
            t.assertTrue(ok, s.message); t.verifyFalse(file.images.pixelsLoaded);
            [copy, ok, s] = file.readAll(Backend="matlab");
            t.assertTrue(ok, s.message); t.verifyEqual(copy.images.data, uint8(197));
            [image, ok, s] = file.images.read();
            if nfx.internal.hasNativeReader()
                t.assertTrue(ok, s.message);
                t.verifyEqual(image.data, uint8(197));
            else
                t.verifyFalse(ok); t.verifyEqual(s.code, 'MissingDependency');
                t.verifyFalse(s.pixels_complete);
                t.verifyFalse(image.pixelsLoaded);
                [copy, ok, s] = file.readSegment(1);
                t.verifyFalse(ok); t.verifyEqual(s.code, 'MissingDependency');
                t.verifyFalse(copy.images.pixelsLoaded);
                t.verifyError(@() file.images.data, 'nfx:ReadPixels');
            end
            file = nfx.File.read(path);
            t.verifyEqual(file.images.data, uint8(197));
        end

        function olderSavedSourceRetainsOptions(t)
            old = struct('jpeg2000Threads', 7, 'jpeg2000Backend', 'matlab');
            opts = nfx.internal.sourceDecoder(old);
            t.verifyEqual(opts.jpeg2000Threads, 7);
            t.verifyEqual(opts.jpeg2000Backend, 'matlab');
            t.verifyEqual(opts.backend, 'auto');
            t.verifyEqual(opts.threads, 4);
        end

        function assembledFilesRetainImageChoices(t)
            path = fullfile(t.folder, 'input.ntf');
            putBytes(path, literalReaderFile());
            native = nfx.File.read(path, Backend="native");
            host = nfx.File.read(path, Backend="matlab");
            added = nfx.File(header=host.header) + native.images(1);
            replaced = host.replaceImage(1, native.images(1));
            for source = [added replaced]
                [file, ok, s] = source.readAll(Threads=1);
                if nfx.internal.hasNativeReader()
                    t.assertTrue(ok, s.message);
                    t.verifyEqual(file.images.data, uint8(197));
                else
                    t.verifyFalse(ok);
                    t.verifyEqual(s.code, 'MissingDependency');
                    t.verifyFalse(file.images.pixelsLoaded);
                    output = fullfile(t.folder, 'output.ntf');
                    t.verifyError(@() source.write(output), 'nfx:ReadPixels');
                    t.verifyFalse(isfile(output));
                end
                [file, ok, s] = source.readAll(Backend="matlab");
                t.assertTrue(ok, s.message);
                t.verifyEqual(file.images.data, uint8(197));
            end
        end

        function matlabRetainsExactLayout(t, type, shape)
            [filename, values] = prepareImage(t, type, shape);
            [copy, ok, s] = nfx.File.read(filename, Backend='matlab', readAll=true);
            t.assertTrue(ok, s.message);
            t.verifyEqual(copy.images.data, values);
        end
    end
    methods (Test, TestTags = {'NativeReader'})
        function directAndPublicParity(t, type, shape)
            [filename, values] = prepareImage(t, type, shape);
            [deferred, ok, s] = nfx.File.read(filename, Backend='native');
            t.assertTrue(ok, s.message);
            t.verifyEqual(deferred.images.data, values);
            [selected, ok, s] = deferred.readSegment(1);
            t.assertTrue(ok, s.message);
            t.verifyTrue(selected.images.pixelsLoaded);
            t.verifyEqual(selected.images.data, values);
            bytes = readBytes(filename);
            entry = nfx.internal.indexNITF(bytes);
            entry = entry.images;
            args = [shape 3 4 entry.layout.nbpp double(entry.layout.imode)];
            payload = bytes(entry.location.dataOffset + 1:end);
            t.verifyEqual(nfx.internal.readerMex('nc', payload, args, numel(values)), values);
            exact = fullfile(t.folder, 'copied.ntf');
            selected.write(exact);
            t.verifyEqual(readBytes(exact), bytes);
        end

        function strictGateway(t)
            t.assertTrue(nfx.internal.hasNativeReader(), 'Run buildNativeReader.');
            t.verifyEqual(nfx.internal.readerMex('info'), 'nfx-reader/5');
            args = [1 1 1 1 1 1 8 double('B')];
            for bad = {1, [args 1], uint32(args), sparse(args), args.', ...
                    [NaN args(2:end)], [1i args(2:end)], [Inf args(2:end)]}
                [pixels, code, ~, ~] = nfx.internal.readerMex('nc', uint8(0), bad{1}, 1);
                t.verifyEqual(code, 'InvalidInput'); t.verifyEmpty(pixels);
            end
            for bad = {[], 1, uint16(0), uint8([1; 2]), zeros(1, 1, 2, 'uint8')}
                [pixels, code, ~, ~] = nfx.internal.readerMex('nc', bad{1}, args, 1);
                t.verifyEqual(code, 'InvalidInput'); t.verifyEmpty(pixels);
            end
            args(1) = 2;
            [~, code, ~, ~] = nfx.internal.readerMex('nc', uint8(0), args, 1);
            t.verifyEqual(code, 'ResourceLimit');
            [~, code, ~, ~] = nfx.internal.readerMex('nc', uint8(0), args, 2);
            t.verifyEqual(code, 'MalformedFile');
            [~, code, ~, ~] = nfx.internal.readerMex(['nc' char(0)], uint8(0), args, 2);
            t.verifyEqual(code, 'InvalidInput');
        end

        function paddingErrorsAreAtomicAndLocated(t)
            source = fixtureFile(reshape(uint16(1:35), 5, 7));
            path = fullfile(t.folder, 'padding.ntf');
            source.write(path);
            bytes = readBytes(path); bytes(end) = 13; putBytes(path, bytes);
            for backend = ["matlab", "native", "auto"]
                [copy, ok, s] = nfx.File.read(path, Backend=backend);
                t.assertTrue(ok, s.message);
                [copy, ok, s] = copy.readAll();
                t.verifyFalse(ok); t.verifyFalse(copy.images.pixelsLoaded);
                t.verifyFalse(s.pixels_complete);
                t.verifyEqual(s.code, 'UnsupportedFeature');
                t.verifyEqual(s.index, 1); t.verifyEqual(s.offset, numel(bytes) - 24);
            end
        end
    end
end

function [filename, values] = prepareImage(t, type, shape)
    values = cast(reshape(mod((0:prod(shape)-1) * 397 + 259, ...
        double(intmax(type)) + 1), shape), type);
    if shape(4) > 1
        source = fixtureMotion(values);
    elseif shape(3) > 1
        source = fixtureFile(values, 'MULTI');
    else
        source = fixtureFile(values);
    end
    filename = fullfile(t.folder, 'layout.ntf');
    source.write(filename);
end
