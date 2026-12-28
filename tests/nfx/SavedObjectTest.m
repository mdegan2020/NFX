classdef SavedObjectTest < NfxTest
    %SavedObjectTest - MAT checkpoints for retained and source-backed values
    properties (TestParameter)
        format = struct('classic', '-v7', 'hdf5', '-v7.3')
    end
    methods (Test)
        function fileAndCollectionCheckpoints(t, format)
            saveCompatibilityCases(t.folder, format);
            copy = fullfile(t.folder, 'restored');
            mkdir(copy);
            checkCompatibilityCases(t.folder, copy);
            t.verifyTrue(isfile(fullfile(copy, 'loaded-images.ntf')));
        end

        function restoredIndexChecksSource(t)
            [file, pixels] = literalJPEG();
            path = fullfile(t.folder, 'source.ntf');
            putBytes(path, file);
            pending = nfx.File.read(path, IndexImages=true);
            loaded = pending.readAll();
            checkpoint = fullfile(t.folder, 'values.mat');
            save(checkpoint, 'pending', 'loaded');
            state = load(checkpoint);
            putBytes(path, [file 0]);
            [unchanged, ok, s] = state.pending.readAll();
            t.verifyFalse(ok);
            t.verifyEqual(s.code, 'SourceChanged');
            t.verifyFalse(unchanged.images.pixelsLoaded);
            delete(path);
            [~, ok, s] = state.pending.images.readRegion();
            t.verifyFalse(ok);
            t.verifyEqual(s.code, 'IOError');
            t.verifyEqual(state.loaded.images.data, pixels);
            out = fullfile(t.folder, 'retained.ntf');
            state.loaded.write(out);
            t.verifyEqual(readBytes(out), file);
        end

        function preservesExtendedWaveletPrecision(t)
            [file, pixels] = literalWavelet(11, 'EPJE');
            source = fullfile(t.folder, 'wavelet.ntf');
            putBytes(source, file);
            deferred = nfx.File.read(source, IndexImages=true, Backend='matlab');
            loaded = deferred.readAll();
            checkpoint = fullfile(t.folder, 'compression.mat');
            save(checkpoint, 'deferred', 'loaded');
            restored = load(checkpoint);
            t.verifyEqual(restored.deferred.images.readRegion(), pixels);
            t.verifyEqual(restored.loaded.images.data, pixels);
            output = fullfile(t.folder, 'wavelet-copy.ntf');
            restored.loaded.write(output);
            t.verifyEqual(readBytes(output), file);
        end
    end
end
