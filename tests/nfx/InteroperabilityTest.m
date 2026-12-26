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
    methods (Test, TestTags = {'ExternalCorpus', 'NativeReader', 'OpenJPEGMex'})
        function referenceNative(t)
            checkReaderCorpus(getenv('NFX_TEST_CORPUS'), t.folder, 'native');
        end
    end
end
