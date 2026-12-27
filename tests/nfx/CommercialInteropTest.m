classdef CommercialInteropTest < NfxTest
    %CommercialInteropTest - Independent commercial metadata controls
    properties (TestParameter)
        invalidMark = {struct('at', 120, 'value', 'S'), ...
            struct('at', 121, 'value', 'X '), ...
            struct('at', 123, 'value', 'X'), ...
            struct('at', 134, 'value', '1'), ...
            struct('at', 121, 'value', ['US' repmat(' ', 1, 11) 'CH']), ...
            struct('at', 121, 'value', ['US' repmat(' ', 1, 11) '##']), ...
            struct('at', 136, 'value', 'X'), ...
            struct('at', 297, 'value', '1'), ...
            struct('at', 528, 'value', 'C')}
    end
    methods (Test)
        function standardAndLegacyProcessingIndicators(t)
            [tre, raw] = fixturePublishedTRE('CSPROA');
            raw(61:64) = uint8('CORR');
            tre = nfx.CSPROA(reserved_6='CORR', bwc=tre.bwc);
            t.verifyNumElements(raw, 120);
            t.verifyEqual(tre.payload(), raw);
            [decoded, ok, status] = nfx.CSPROA.deserialize(raw);
            t.assertTrue(ok, status.message);
            t.verifyEqual(decoded.reserved_6, 'CORR');
            t.verifyTrue(decoded.validate().complete);
            legacy = [raw(1:48) uint8(' ') raw(49:end)];
            [decoded, ok, status] = nfx.CSPROA.deserialize(legacy);
            t.assertTrue(ok, status.message);
            t.verifyEqual(decoded.payload(), legacy);
            t.verifyFalse(decoded.validate().complete);
            legacy(49) = uint8('!');
            [~, ok] = nfx.CSPROA.deserialize(legacy);
            t.verifyFalse(ok);
        end

        function importedExceptionsStayVisible(t)
            [image, raw] = fixturePublishedTRE('PIAIMC');
            image.sattrack = '00000000';
            t.verifyFalse(image.validate().valid);
            raw(end-7:end) = uint8(image.sattrack);
            [read, ok, status] = nfx.PIAIMC.deserialize(raw);
            t.assertTrue(ok, status.message);
            t.verifyEqual(read.payload(), raw);
            t.verifyFalse(read.validate().complete);
            read.sattrack = '00010000';
            t.verifyFalse(read.validate().valid);
            raw(end) = uint8('1');
            [~, ok] = nfx.PIAIMC.deserialize(raw);
            t.verifyFalse(ok);

            [usage, raw] = fixturePublishedTRE('USE00A');
            usage.max_lp_seg = 6501;
            t.verifyFalse(usage.validate().valid);
            raw(80:85) = uint8('006501');
            [read, ok, status] = nfx.USE00A.deserialize(raw);
            t.assertTrue(ok, status.message);
            t.verifyEqual(read.payload(), raw);
            t.verifyFalse(read.validate().complete);
            [base, image] = fixtureFile();
            file = base.replaceImage(1, image + read);
            path = fullfile(t.folder, 'import.ntf');
            file.write(path);
            [file, ok, s] = nfx.File.read(path, readAll=true);
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.metadata_complete);
            t.verifyEqual(file.images.USE00A().payload(), raw);
            read.max_lp_seg = 1;
            t.verifyFalse(read.validate().valid);
            read.max_lp_seg = NaN;
            t.verifyTrue(read.validate().complete);
        end

        function rejectsUnsupportedSecurityFields(t, invalidMark)
            raw = literalReaderFile();
            range = invalidMark.at + (0:numel(invalidMark.value)-1);
            raw(range) = uint8(invalidMark.value);
            [file, ok] = nfx.internal.FileReader.readBytes(raw);
            t.verifyFalse(ok);
            t.verifyEmpty(file.images);
        end

        function securityCopiesMatchTheirOwners(t)
            [base, image] = fixtureFile();
            text = fixtureText();
            base.header.fsclsy = 'US';
            base.header.fsctlh = '1';
            image.header.isclsy = 'US';
            image.header.isctlh = '2';
            text.header.tsclsy = 'US';
            document = fixtureAdditionalTRE('SECURA');
            document.fdattim = base.header.fdt;
            document.secflds(2:3) = uint8('US');
            fileCopy = document;
            fileCopy.secflds(15) = uint8('1');
            imageCopy = document;
            imageCopy.secflds(15) = uint8('2');
            wrong = base + document;
            report = wrong.validate();
            t.verifyTrue(any(strcmp({report.issues.id}, 'SecurityOwnerFields')));
            wrong = image + fileCopy;
            report = wrong.validate();
            t.verifyTrue(any(strcmp({report.issues.id}, 'SecurityOwnerFields')));
            wrong = text + imageCopy;
            report = wrong.validate();
            t.verifyTrue(any(strcmp({report.issues.id}, 'SecurityOwnerFields')));

            file = nfx.File(header=base.header) + fileCopy + ...
                (image + imageCopy) + (text + document);
            path = fullfile(t.folder, 'security.ntf');
            file.write(path);
            [copy, ok, s] = nfx.File.read(path);
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.metadata_complete);
            t.verifyEqual(copy.SECURA().secflds, fileCopy.secflds);
            t.verifyEqual(copy.images.SECURA().secflds, imageCopy.secflds);
            t.verifyEqual(copy.texts.SECURA().secflds, document.secflds);
            raw = readBytes(path);
            raw(134) = uint8('2');
            putBytes(path, raw);
            [copy, ok, s] = nfx.File.read(path);
            t.verifyFalse(ok);
            t.verifySubstring(s.message, 'SECFLDS');
            t.verifyEmpty(copy.images);
            for at = [1 3 4 15 16 17 168]
                damaged = imageCopy;
                damaged.secflds(at) = uint8(0);
                if at == 168, damaged.secflds(at) = 1; end
                t.verifyFalse(damaged.validate().valid);
            end
        end

        function markedTextAndDescriptorRoundTrip(t)
            file = fixtureFile();
            text = fixtureText();
            text.header.tsclsy = 'US';
            text.header.tsctlh = '1';
            header = nfx.DESHeader(desid='EXAMPLE', desclas='U', ...
                desclsy='US', desctlh='1');
            des = nfx.DESSegment(uint8([1 255 0]), header=header);
            file = file + text + des;
            path = fullfile(t.folder, 'marked.ntf');
            file.write(path);
            [read, ok, s] = nfx.File.read(path, readAll=true);
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.metadata_complete);
            t.verifyEqual(read.texts.header, text.header);
            t.verifyEqual(read.des.header, header);
            t.verifyTrue(any(strcmp({read.validate().issues.id}, 'MarkingsUnchecked')));

            tre = fixtureCSATTB();
            tre.desclsy = 'US';
            tre.desctlh = '1';
            record = tre.segment();
            [restored, ok, s] = nfx.CSATTB.deserialize(record.data, record.header);
            t.assertTrue(ok, s.message);
            t.verifyEqual(restored.desclsy, 'US');
            t.verifyEqual(restored.desctlh, '1');
            t.verifyEqual(restored.segment().header, record.header);
        end

        function nonDisplayCloudMask(t)
            [base, image] = fixtureFile(uint8([0 255; 254 253]));
            h = image.header;
            h.irep = 'NODISPLY'; h.icat = 'CLOUD'; h.iid1 = 'CC';
            cloud = nfx.ImageSegment(image.data, header=h) + ...
                fixtureAdditionalTRE('CSCCGA');
            file = nfx.File(header=base.header) + cloud;
            path = fullfile(t.folder, 'cloud.ntf');
            file.write(path);
            [read, ok, s] = nfx.File.read(path, readAll=true);
            t.assertTrue(ok, s.message);
            t.verifyEqual(read.images.header.irep, 'NODISPLY');
            t.verifyEqual(read.images.data, image.data);
            cloud.data = uint8([1 255; 254 253]);
            t.verifyFalse(cloud.validate().valid);
        end
    end
end
