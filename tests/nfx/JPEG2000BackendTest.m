classdef JPEG2000BackendTest < NfxTest
    %JPEG2000BackendTest - Exercise selection with isolated gateway installations
    properties (TestParameter)
        installation = {'missing', 'unloadable'}
    end
    methods (Test)
        function intermediatePrecisionWithNoGateway(t, installation)
            [bytes, expected] = literalWavelet(11, 'EPJE');
            path = fullfile(t.folder, 'eleven.ntf');
            putBytes(path, bytes);
            stageGateways(t, installation);
            [file, ok, s] = nfx.File.read(path, IndexImages=true);
            t.assertTrue(ok, s.message);
            [loaded, ok, s] = file.readAll();
            t.assertTrue(ok, s.message);
            t.verifyEqual(loaded.images.data, expected);
            t.verifyEqual(file.images.readRegion(Rows=[4 7]), expected(4:7, :));
            for backend = ["mex" "native"]
                [failed, ok, s] = file.readAll(JPEG2000Backend=backend);
                t.verifyFalse(ok);
                t.verifyEqual(s.code, 'MissingDependency');
                t.verifyFalse(failed.images.pixelsLoaded);
                [chip, ok, s] = file.images.readRegion( ...
                    Rows=[4 7], JPEG2000Backend=backend);
                t.verifyFalse(ok);
                t.verifyEqual(s.code, 'MissingDependency');
                t.verifyEmpty(chip);
            end
        end

        function unavailableBinariesAreNotDecoderFailures(t, installation)
            stageGateways(t, installation);
            verifyUnavailable(t);
            path = fullfile(t.folder, 'literal.ntf');
            putBytes(path, literalReaderFile());
            [file, ok, s] = nfx.File.read(path, readAll=true);
            t.assertTrue(ok, s.message);
            t.verifyEqual(file.images.data, uint8(197));
            [~, ok, s] = nfx.File.read(path, Backend="native", readAll=true);
            t.verifyFalse(ok);
            t.verifyEqual(s.code, 'MissingDependency');
        end
    end
    methods (Test, TestTags = {'NativeReader'})
        function wrongVersionIsRejectedBeforeDecoding(t)
            % The reader is a real, loadable MEX with a different info token.
            misplaced = which('nfx.internal.readerMex');
            t.assertEqual(exist(misplaced, 'file'), 3);
            stageGateways(t, 'wrongVersion', misplaced);
            t.assertEqual(nfx.internal.openjpegMex('info'), 'nfx-reader/5');
            verifyUnavailable(t);
            t.verifyError(@() nfx.internal.requireOpenJPEGMex(), ...
                'nfx:OpenJPEGMexVersion');
        end
    end
    methods (Test, TestTags = {'OpenJPEG'})
        function automaticReadsUseMatlabWhenUnavailable(t, installation)
            values = reshape(uint16(0:32*33-1), 32, 33);
            [file, image] = fixtureFile(values);
            image.header.nppbh = 1024;
            image.header.nppbv = 1024;
            image = image.compress(getenv('NFX_OPENJPEG'), Profile="NPJE");
            file = file.replaceImage(1, image);
            path = fullfile(t.folder, 'valid.ntf');
            file.write(path);
            stageGateways(t, installation);

            [pending, ok, s] = nfx.File.read(path, IndexImages=true);
            t.assertTrue(ok, s.message);
            t.verifyEqual(pending.images.readRegion(Rows=[4 7]), values(4:7, :));
            [loaded, ok, s] = pending.readSegment(1);
            t.assertTrue(ok, s.message);
            t.verifyEqual(loaded.images.data, values);
            t.verifyEqual(pending.images.data, values);
            t.verifyFalse(pending.images.pixelsLoaded);
            t.verifyEqual(nfx.JPEG2000.decode(image.compression.codestream), values);

            for backend = ["mex", "native"]
                [failed, ok, s] = pending.readAll(JPEG2000Backend=backend);
                t.verifyFalse(ok);
                t.verifyEqual(s.code, 'MissingDependency');
                t.verifyFalse(failed.images.pixelsLoaded);
                [v, ok, s] = pending.images.readRegion(JPEG2000Backend=backend);
                t.verifyFalse(ok);
                t.verifyEmpty(v);
                t.verifyEqual(s.code, 'MissingDependency');
            end
        end
    end
    methods (Test, TestTags = {'OpenJPEGMex'})
        function compatibleCodecTakesOverForMissingReader(t)
            values = reshape(uint8(mod(1:32*33, 251)), 32, 33);
            packed = nfx.JPEG2000(values, Backend="mex");
            stageGateways(t, 'codecOnly');
            t.verifyEqual(nfx.internal.waveletBackend('auto'), 'mex');
            t.verifyEqual(nfx.internal.waveletBackend('native'), 'mex');
            t.verifyEqual(nfx.JPEG2000.decode(packed.codestream), values);
            % Failure after selection must never trigger an imread retry.
            injectIOFailure(t, 'imread', sprintf(['function x=imread(varargin)\n' ...
                'x=uint8(1);\nend\n']));
            [v, ok, s] = nfx.internal.decodeJPEG2000(uint8([255 79 255 217]), 'auto');
            t.verifyFalse(ok);
            t.verifyEmpty(v);
            t.verifyEqual(s.code, 'MalformedFile');
            [v, ok, s] = nfx.internal.decodeJPEG2000( ...
                packed.codestream, 'auto', 1, numel(values) - 1);
            t.verifyFalse(ok);
            t.verifyEmpty(v);
            t.verifyEqual(s.code, 'ResourceLimit');
        end
    end
end

function verifyUnavailable(t)
    [v, gateways] = nfx.version();
    absent = struct('available', false, 'version', '', 'info', '');
    t.verifyEqual(v, nfx.version());
    t.verifyEqual(gateways.reader, absent);
    t.verifyEqual(gateways.openjpeg, absent);
    t.verifyFalse(nfx.internal.hasOpenJPEGMex());
    t.verifyFalse(nfx.internal.hasOpenJPEGRegions());
    t.verifyEqual(nfx.internal.waveletBackend('auto'), 'matlab');
    t.verifyEqual(nfx.internal.waveletBackend('auto', true), 'matlab');
    for backend = {'mex', 'native'}
        [v, ok, s] = nfx.internal.decodeJPEG2000(uint8(0), backend{1});
        t.verifyFalse(ok);
        t.verifyEmpty(v);
        t.verifyEqual(s.code, 'MissingDependency');
    end
end

function stageGateways(t, installation, misplaced)
    % Shadow the optional binaries only in this test's temporary namespace.
    folder = fullfile(t.folder, '+nfx', '+internal');
    mkdir(folder);
    stub = uint8(sprintf(['function v=readerMex(varargin)\n' ...
        'error(''test:UnexpectedReader'',''Unexpected call.'');\nend\n']));
    if strcmp(installation, 'unloadable')
        putBytes(fullfile(folder, ['readerMex.' mexext]), uint8('Invalid MEX'));
    else
        putBytes(fullfile(folder, 'readerMex.m'), stub);
    end
    switch installation
        case 'missing'
            putBytes(fullfile(folder, 'openjpegMex.m'), ...
                uint8(strrep(char(stub), 'readerMex', 'openjpegMex')));
        case 'unloadable'
            putBytes(fullfile(folder, ['openjpegMex.' mexext]), uint8('Invalid MEX'));
        case 'wrongVersion'
            copyfile(misplaced, fullfile(folder, ['openjpegMex.' mexext]));
    end
    t.applyFixture(matlab.unittest.fixtures.PathFixture(t.folder));
    releaseGateways();
    t.addTeardown(@releaseGateways);
    t.assertTrue(startsWith(which('nfx.internal.readerMex'), folder));
    t.assertFalse(nfx.internal.hasNativeReader());
    if ~strcmp(installation, 'codecOnly')
        t.assertTrue(startsWith(which('nfx.internal.openjpegMex'), folder));
    end
end

function releaseGateways()
    clear('nfx.internal.readerMex', 'nfx.internal.openjpegMex');
end
