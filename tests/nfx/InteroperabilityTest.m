classdef InteroperabilityTest < NfxTest
    methods (Test)
        function pixelDigestUsesLittleEndianArrayOrder(t)
            t.verifyEqual(readerDigest(uint16([1 65535 258])), ...
                'c040df600cefbd7b80573c7aaa884aeabe471d80ecbf715a909bcf9da856841e');
        end

        function independentLiteralAndNegativeControls(t)
            path = fullfile(t.folder, 'literal.ntf');
            putBytes(path, literalReaderFile());
            hash = '5a0ec31daa84fa27666da56af259b9351086bba0b9ab4aa6007e3e6fb1866b47';
            image = struct('iid1', 'IMAGE', 'rows', 1, 'columns', 1, ...
                'bands', 1, 'frames', 1, 'ic', 'NC', 'profile', 'NC', ...
                'pixelClass', 'uint8', 'nbpp', 8, 'abpp', 8, ...
                'pixels', hash, 'stored', hash);
            ref = struct('file', 'literal.ntf', 'sha256', readerDigest(path), ...
                'ostaid', 'ORIGIN', 'texts', 0, 'des', 0, 'images', image);
            spec = struct('version', 1, 'producer', 'literal', 'files', ref);
            manifest = fullfile(t.folder, 'manifest.json');
            check = @() checkReaderCorpus(manifest, t.folder, 'matlab');
            putBytes(manifest, uint8(jsonencode(spec)));
            check();
            spec.files.images.pixels = readerDigest(uint8(198));
            putBytes(manifest, uint8(jsonencode(spec)));
            t.verifyError(check, 'oracle:Pixels');
            spec.files.images.stored = readerDigest(uint8(198));
            putBytes(manifest, uint8(jsonencode(spec)));
            t.verifyError(check, 'oracle:Stored');
            putBytes(path, literalReaderFile() + 1);
            t.verifyError(check, 'oracle:File');
        end

        function mixedExpectationsCheckStageBytesAndSamples(t)
            path = fullfile(t.folder, 'literal.ntf');
            putBytes(path, literalReaderFile());
            hash = readerDigest(uint8(197));
            image = struct('iid1', 'IMAGE', 'rows', 1, 'columns', 1, ...
                'bands', 1, 'frames', 1, 'ic', 'NC', 'profile', 'NC', ...
                'pixelClass', 'uint8', 'nbpp', 8, 'abpp', 8, ...
                'pixels', hash, 'stored', hash);
            good = struct('file', 'literal.ntf', 'sha256', readerDigest(path), ...
                'ostaid', 'ORIGIN', 'texts', 0, 'des', 0, 'images', image, ...
                'expect', 'semantic');
            short = fullfile(t.folder, 'short.ntf');
            putBytes(short, uint8('NITF02.10'));
            bad = struct('file', 'short.ntf', 'sha256', readerDigest(short), ...
                'expect', 'reject', 'stage', 'metadata', ...
                'code', 'MalformedFile', 'offset', 0);
            damaged = fullfile(t.folder, 'damaged.ntf');
            bytes = literalJPEG(12);
            bytes(end) = 0;
            putBytes(damaged, bytes);
            pixels = struct('file', 'damaged.ntf', 'sha256', readerDigest(damaged), ...
                'expect', 'reject', 'stage', 'pixels', 'code', 'MalformedFile', ...
                'index', 1);
            spec = struct('version', 2, 'producer', 'literal', ...
                'files', {{good, bad, pixels}});
            manifest = fullfile(t.folder, 'manifest.json');
            check = @() checkReaderCorpus(manifest, t.folder, 'matlab');
            putBytes(manifest, uint8(jsonencode(spec)));
            check();
            spec.files{2}.offset = 1;
            putBytes(manifest, uint8(jsonencode(spec)));
            t.verifyError(check, 'oracle:Rejection');
            spec.files{2}.stage = 'pixels';
            putBytes(manifest, uint8(jsonencode(spec)));
            t.verifyError(check, 'oracle:Stage');
            spec.files{1}.expect = 'maybe';
            putBytes(manifest, uint8(jsonencode(spec)));
            t.verifyError(check, 'oracle:Manifest');
        end
    end
    methods (Test, TestTags = {'ExternalCorpus'})
        function referenceMATLAB(t)
            checkReaderCorpus(getenv('NFX_TEST_CORPUS'), t.folder, 'matlab');
        end
        function referenceAuto(t)
            checkReaderCorpus(getenv('NFX_TEST_CORPUS'), t.folder, 'auto');
        end
    end
    methods (Test, TestTags = {'ExternalCorpus', 'OpenJPEGMex'})
        function referenceMex(t)
            checkReaderCorpus(getenv('NFX_TEST_CORPUS'), t.folder, 'mex');
        end
    end
    methods (Test, TestTags = {'ExternalCorpus', 'NativeReader'})
        function referenceNative(t)
            checkReaderCorpus(getenv('NFX_TEST_CORPUS'), t.folder, 'native');
        end
    end
end
