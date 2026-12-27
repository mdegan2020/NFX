classdef WaveletInteropTest < NfxTest
    %WaveletInteropTest - Read external reversible profiles without an encoder
    properties (TestParameter)
        profile = {'NPJE','EPJE'}
        bits = {8, 9, 10, 11, 12, 13, 14, 15, 16}
        damage = {'precisionLow','precisionHigh','signed','qcdStyle', ...
            'qcdBits','qcdLow','qcdHigh','abpp','bands','rate', ...
            'decreasing','zero','levels'}
    end
    methods (Test)
        function independentMatlabDecode(t, bits, profile)
            checkRead(t, bits, profile, 'matlab');
        end

        function importedPositionsAndEdits(t)
            [raw, pixels] = literalWavelet();
            [file, ok, s] = nfx.internal.FileReader.readBytes(raw);
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.metadata_complete);
            image = file.images;
            t.verifyEqual({image.tre_records.tag}, {'FREESA','J2KLRA','FREESA'});
            t.verifyEqual([image.tre_records.id], [1 0 2]);
            t.verifyEqual(image.tre_ids, [1 2]);
            t.verifyEqual(image.J2KLRA().bitrate(18:19), [3.5 3.9], AbsTol=0);
            output = fullfile(t.folder, 'copy.ntf');
            file.write(output);
            t.verifyEqual(readBytes(output), raw);

            image = image.removeTRE(1) + nfx.FREESA(5);
            t.verifyEqual([image.tre_records.id], [0 2 3]);
            image.header.isubcat = 510;
            file = file.replaceImage(1, image);
            file.write(output, Overwrite=true);
            [edited, ok, s] = nfx.File.read(output, readAll=true);
            t.assertTrue(ok, s.message);
            t.verifyEqual(edited.images.header.isubcat, 510);
            t.verifyEqual(edited.images.data, pixels);
            t.verifyEqual(edited.images.tre_records(1).tag, 'J2KLRA');
            t.verifyEqual(edited.images.J2KLRA().payload(), image.J2KLRA().payload());
            uncompressed = edited.images.uncompress();
            t.verifyEqual(uncompressed.header.nbpp, 16);
            t.verifyEqual(uncompressed.header.abpp, 11);
            t.verifyEqual(uncompressed.treCount('J2KLRA'), 0);
        end

        function rejectsInconsistentProfiles(t, damage)
            [raw, ~, ~, offset] = literalWavelet();
            start = strfind(char(raw), 'J2KLRA00251') + 11;
            qcd = offset + 2 + 43 + 14 + 5;
            switch damage
                case 'precisionLow'
                    raw(816:817) = uint8('07');
                case 'precisionHigh'
                    raw(816:817) = uint8('17');
                case 'signed'
                    raw(offset + 43) = 138;
                case 'qcdStyle'
                    raw(qcd) = 65;
                case 'qcdBits'
                    raw(qcd + 1) = 97;
                case 'qcdLow'
                    raw(qcd + 1) = 8 * 10;
                case 'qcdHigh'
                    raw(qcd + 4) = 8 * 15;
                case 'abpp'
                    raw(773:774) = uint8('10');
                case 'bands'
                    raw(start + 7) = uint8('2');
                case 'rate'
                    raw(780:783) = uint8('N999');
                case 'decreasing'
                    raw(start + 26 + (0:8)) = uint8('00.010000');
                case 'zero'
                    raw(start + 14 + (0:8)) = uint8('00.000000');
                case 'levels'
                    raw(start + 2) = uint8('4');
            end
            [file, ok, s] = nfx.internal.FileReader.readBytes(raw);
            t.verifyFalse(ok);
            t.verifyEmpty(file.images);
            t.verifyNotEqual(s.code, 'OK');
        end

        function memoryAccountingUsesNativeContainer(t)
            [raw, pixels, stream] = literalWavelet();
            input = fullfile(t.folder, 'eleven.ntf');
            putBytes(input, raw);
            [file, ok, s] = nfx.File.read(input);
            t.assertTrue(ok, s.message);
            [retained, ~, samples] = nfx.internal.imageReadMemory(file.images, 1);
            t.verifyEqual(samples, numel(pixels));
            t.verifyEqual(retained, numel(stream) + 2 * numel(pixels));
        end
    end
    methods (Test, TestTags = {'OpenJPEGMex'})
        function compiledCodec(t, profile)
            checkRead(t, 11, profile, 'mex');
        end
    end
    methods (Test, TestTags = {'NativeReader'})
        function compiledReader(t, profile)
            checkRead(t, 11, profile, 'native');
        end
    end
end

function checkRead(t, bits, profile, backend)
    [raw, pixels, stream] = literalWavelet(bits, profile);
    input = fullfile(t.folder, 'external.ntf');
    putBytes(input, raw);
    [file, ok, s] = nfx.File.read(input, JPEG2000Backend=backend, IndexImages=true);
    t.assertTrue(ok, s.message);
    t.verifyFalse(s.metadata_complete);
    t.verifyTrue(file.images.isIndexed);
    t.verifyEqual(file.header.fsclsy, 'US');
    t.verifyEqual(file.header.fsctlh, '1');
    t.verifyEqual(file.images.header.isclsy, 'US');
    t.verifyEqual(file.images.header.isctlh, '1');
    t.verifyEqual(file.images.header.isubcat, 478.5);
    t.verifyEqual(file.images.header.nbpp, bits);
    t.verifyEqual(file.images.header.abpp, bits);
    t.verifyEqual([file.images.tre_records.id], [1 0 2]);
    output = fullfile(t.folder, 'out.ntf');
    file.write(output, PassThrough=true);
    t.verifyEqual(readBytes(output), raw);
    [region, ok, s] = file.images.readRegion(Rows=[5 10], Columns=[2 13]);
    t.assertTrue(ok, s.message);
    t.verifyFalse(s.metadata_complete);
    t.verifyEqual(region, pixels(5:10, 2:13));
    [loaded, ok, s] = file.readAll();
    t.assertTrue(ok, s.message);
    t.verifyEqual(loaded.images.data, pixels);
    t.verifyEqual(loaded.images.header.nbpp, bits);
    t.verifyEqual(loaded.images.compression.profile, profile);
    t.verifyEqual(loaded.images.compression.codestream, stream);
    t.verifyEqual(nfx.JPEG2000.decode(stream, Backend=backend), pixels);
    loaded.write(output, Overwrite=true);
    t.verifyEqual(readBytes(output), raw);
end
