classdef FileReadTest < NfxTest
    properties (TestParameter)
        invalidFilename = {42, [], '', "", missing, ["a", "b"], ['a'; 'b'], char(0)}
        invalidLimit = {0, -1, 1.5, Inf, NaN, single(1), [1 2], 1i}
    end
    methods (Test)
        function mixedNativeImagesMetadataAndTextRoundTrip(t)
            [base, first] = fixtureFile(uint8([0 255; 1 2]));
            [~, second] = fixtureFile(uint16([0 256 65535]));
            first.header.icom = 'First image';
            second.header.icom = repmat('B', 9, 80);
            second.header.abpp = 16;
            first = first + nfx.FREESA(3) + nfx.FREESA(7);
            text = fixtureText(sprintf('one\ntwo'));
            source = nfx.File(header=base.header) + first + text + second;
            filename = fullfile(t.folder, 'source.ntf'); source.write(filename);
            [file, ok, status] = nfx.File.read(filename, readAll=true);
            t.assertTrue(ok, status.message);
            t.verifyEqual(file.images(1).data, first.data);
            t.verifyEqual(file.images(2).data, second.data);
            t.verifyEqual(file.images(1).header.icom, first.header.icom);
            t.verifyEqual(file.images(2).header.icom, second.header.icom);
            t.verifyEqual(file.texts.data, text.data);
            t.verifyEqual(file.images(2).header.abpp, 16);
            t.verifyEqual(nitfread(filename, 1), file.images(1).data);
            t.verifyEqual(nitfread(filename, 2), file.images(2).data);
            [record, found] = file.images(1).FREESA(2);
            t.verifyTrue(found); t.verifyEqual(numel(record.payload()), 7);
            output = fullfile(t.folder, 'rewritten.ntf'); file.write(output);
            t.verifyEqual(readBytes(output), readBytes(filename));
        end

        function motionAndEffectiveFrameMetadataRoundTrip(t)
            [base, image] = fixtureMotion(); rpc = fixtureRPC();
            wrapper = nfx.FSYNWA(start_frame_number=2) + rpc;
            image = image + wrapper;
            source = nfx.File(header=base.header) + image;
            filename = fullfile(t.folder, 'motion.ntf'); source.write(filename);
            [file, ok, status] = nfx.File.read(filename, readAll=true);
            t.assertTrue(ok, status.message);
            t.verifyEqual(file.images.data, image.data);
            t.verifyEqual(file.images.number_frames, image.number_frames);
            t.verifyEqual(file.effectiveTREs(1, 1), source.effectiveTREs(1, 1));
            t.verifyEqual(file.effectiveTREs(1, 2), source.effectiveTREs(1, 2));
            output = fullfile(t.folder, 'motion-copy.ntf'); file.write(output);
            t.verifyEqual(readBytes(output), readBytes(filename));
        end

        function metadataEditsRemainIndependent(t)
            source = fixtureFile(); filename = fullfile(t.folder, 'edit.ntf');
            source.write(filename);
            [file, ok, status] = nfx.File.read(filename, readAll=true); t.assertTrue(ok, status.message);
            image = file.images(1); [rpc, found] = image.RPC00B(); t.assertTrue(found);
            rpc.err_bias = 1.25;
            image = image.removeTRE(image.tre_ids(1)) + rpc;
            image.header.icom = 'Edited metadata';
            edited = nfx.File(header=file.header) + image;
            output = fullfile(t.folder, 'edited.ntf'); edited.write(output);
            [read, ok, status] = nfx.File.read(output, readAll=true); t.assertTrue(ok, status.message);
            t.verifyEqual(read.images.data, source.images.data);
            t.verifyEqual(read.images.RPC00B().err_bias, 1.25);
            t.verifyEqual(file.images.RPC00B().err_bias, 0);
            t.verifySize(file.images.header.icom, [0 80]);
        end

        function publicLimitsApplyBeforeAllocationAndAcrossImages(t)
            [base, image] = fixtureFile(ones(2, 3, 'uint8'));
            source = nfx.File(header=base.header) + image + image;
            filename = fullfile(t.folder, 'limits.ntf'); source.write(filename);
            count = numel(readBytes(filename));
            [file, ok, status] = nfx.File.read(filename, readAll=true, MaxBytes=count - 1);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'ResourceLimit');
            t.verifyEmpty(file.images);
            [file, ok, status] = nfx.File.read(filename, readAll=true, MaxPixels=11);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'ResourceLimit');
            t.verifyEmpty(file.images);
            [file, ok, status] = nfx.File.read(filename, readAll=true, MaxBytes=count, MaxPixels=12);
            t.assertTrue(ok, status.message); t.verifyNumElements(file.images, 2);
        end

        function invalidFileNamesUseStatus(t, invalidFilename)
            [file, ok, status] = nfx.File.read(invalidFilename, readAll=true);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'InvalidInput');
            t.verifyEmpty(file.images);
        end

        function invalidLimitsUseStatus(t, invalidLimit)
            [~, ok, status] = nfx.File.read('unused.ntf', readAll=true, MaxBytes=invalidLimit);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'InvalidInput');
            [~, ok, status] = nfx.File.read('unused.ntf', readAll=true, MaxPixels=invalidLimit);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'InvalidInput');
        end

        function missingAndTruncatedFilesGiveActionableDiagnostics(t)
            filename = fullfile(t.folder, 'absent.ntf');
            [file, ok, status] = nfx.File.read(filename, readAll=true);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'IOError');
            t.verifyEqual(status.path, filename); t.verifyEmpty(file.images);
            putBytes(filename, uint8('NITF'));
            [file, ok, status] = nfx.File.read(filename, readAll=true);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'MalformedFile');
            t.verifyEqual(status.offset, 0); t.verifyEqual(status.path, filename);
            t.verifyEmpty(file.images);
        end

        function malformedSecondImageHasSubheaderLocation(t)
            [file, image] = fixtureFile(uint8(reshape(1:35, 5, 7)));
            file = file + image;
            path = fullfile(t.folder, 'abpp.ntf');
            file.write(path);
            bytes = readBytes(path);
            info = inspectContainer(path);
            offset = info.images(2).offset;
            bytes(offset + (369:370)) = uint8('09');
            putBytes(path, bytes);
            [copy, ok, status] = nfx.File.read(path);
            t.verifyFalse(ok);
            t.verifyEmpty(copy.images);
            t.verifyEqual(status.code, 'MalformedFile');
            t.verifyEqual(status.scope, 'image');
            t.verifyEqual(status.index, 2);
            t.verifyEqual(status.offset, offset);
            t.verifyEqual(status.path, path);
        end

        function contradictoryABPPAndModeAreRejected(t)
            filename = fullfile(t.folder, 'abpp.ntf'); raw = literalReaderFile();
            raw(773:774) = uint8('01'); putBytes(filename, raw);
            [file, ok, status] = nfx.File.read(filename, readAll=true);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'MalformedFile');
            t.verifyEmpty(file.images);
            raw = literalReaderFile(); raw(795) = uint8('F'); putBytes(filename, raw);
            [file, ok, status] = nfx.File.read(filename, readAll=true);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'MalformedFile');
            t.verifyEmpty(file.images);
        end

        function emptyFileIsMalformedRatherThanInvalidInput(t)
            filename = fullfile(t.folder, 'empty.ntf');
            putBytes(filename, zeros(1, 0, 'uint8'));
            [file, ok, status] = nfx.File.read(filename, readAll=true);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'MalformedFile');
            t.verifyEqual(status.offset, 0); t.verifyEqual(status.path, filename);
            t.verifyEmpty(file.images);
        end

        function textAttachmentCannotReferToAbsentImage(t)
            base = fixtureFile(); source = nfx.File(header=base.header) + fixtureText('text');
            filename = fullfile(t.folder, 'attachment.ntf'); source.write(filename);
            raw = readBytes(filename);
            [index, ok] = nfx.internal.indexNITF(raw); t.assertTrue(ok);
            raw(index.texts.location.headerOffset + (10:12)) = uint8('001');
            putBytes(filename, raw);
            [file, ok, status] = nfx.File.read(filename, readAll=true);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'MalformedFile');
            t.verifyEmpty(file.texts);
        end

        function importedUserAreaIsPreserved(t)
            [base, image] = fixtureFile(uint8(1));
            source = nfx.File(header=base.header) + image;
            filename = fullfile(t.folder, 'user-area.ntf'); source.write(filename);
            raw = readBytes(filename);
            [index, ok] = nfx.internal.indexNITF(raw); t.assertTrue(ok);
            entry = index.images; first = entry.extended.offset - 7;
            finish = entry.extended.offset + entry.extended.length;
            raw(first - 5:finish) = [raw(first:finish) uint8('00000')];
            putBytes(filename, raw);
            [file, ok, status] = nfx.File.read(filename, readAll=true);
            t.assertTrue(ok, status.message);
            t.verifyTrue(status.metadata_complete);
            output = fullfile(t.folder, 'user-area-copy.ntf');
            file.write(output);
            t.verifyEqual(readBytes(output), raw);
        end

        function knownByteBufferCannotSmuggleJ2KLRAIntoUncompressedImage(t)
            % Only the derived compressed snapshot may own original J2KLRA.
            raw = literalReaderFile(); frame = fixtureDecodableTRE('J2KLRA').bytes();
            count = numel(frame) + 3;
            raw = [raw(1:838) uint8(sprintf('%05d000', count)) frame raw(844:end)];
            raw(343:354) = uint8(sprintf('%012d', numel(raw)));
            raw(364:369) = uint8(sprintf('%06d', 439 + count));
            filename = fullfile(t.folder, 'misplaced-j2klra.ntf'); putBytes(filename, raw);
            [file, ok, status] = nfx.File.read(filename, readAll=true);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'MalformedFile');
            t.verifySubstring(status.message, 'J2KLRA'); t.verifyEmpty(file.images);
            t.verifyEqual(status.scope, 'image');
            t.verifyEqual(status.index, 1);
            t.verifyEqual(status.offset, 404);
        end

        function rawInputLimitsAreAlsoChecked(t)
            [file, ok, status] = nfx.internal.FileReader.readBytes(literalReaderFile(), NaN);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'InvalidInput');
            t.verifyEmpty(file.images);
        end

        function overflowMarkingsTravelWithSegments(t)
            [base, image] = fixtureFile(uint8(1));
            image = image.removeTRE(1) + nfx.FREESA(99985);
            text = fixtureText() + nfx.FREESA(9713);
            first = nfx.File(header=base.header) + image + text;
            path = fullfile(t.folder, 'first.ntf');
            first.write(path);
            raw = readBytes(path);
            [index, ok] = nfx.internal.indexNITF(raw);
            t.assertTrue(ok);
            for k = 1:2
                at = index.des(k).location.headerOffset;
                raw(at + (31:32)) = uint8('US');
                raw(at + 44) = uint8('0') + uint8(k);
            end
            putBytes(path, raw);
            [marked, ok, s] = nfx.File.read(path);
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.metadata_complete);
            copy = nfx.File(header=base.header) + marked.images + marked.texts;
            t.verifyEqual(copy.des, marked.des);
            t.verifyFalse(copy.images.validate().complete);
            t.verifyFalse(copy.texts.validate().complete);
            [~, ok, s] = copy.images.readRegion();
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.metadata_complete);
            [loaded, ok, s] = copy.images.read();
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.metadata_complete);
            [~, ok, s] = loaded.read();
            t.assertTrue(ok, s.message);
            t.verifyFalse(s.metadata_complete);

            % Same records and destination index, different source codes.
            raw(index.des(1).location.headerOffset + 44) = uint8('3');
            [other, ok, s] = nfx.internal.FileReader.readBytes(raw);
            t.assertTrue(ok, s.message);
            copy = copy.replaceImage(1, other.images);
            t.verifyEqual(copy.des(1).header.desctlh, '3');
            t.verifyEqual(copy.des(2).header.desctlh, '2');
            out = fullfile(t.folder, 'new.ntf');
            copy.write(out);
            t.verifyEqual(readBytes(out), raw);
            copy = copy.replaceImage(1, image);
            t.verifyEmpty(copy.des(1).header.desctlh);
            t.verifyEmpty(copy.des(1).header.desclsy);
            t.verifyEqual(marked.des(1).header.desctlh, '1');
            removed = loaded.removeTRE(1);
            [~, ok, s] = removed.read();
            t.assertTrue(ok, s.message);
            t.verifyTrue(s.metadata_complete);
            t.verifyTrue(copy.texts.removeTRE(1).validate().complete);
        end

        function editedOverflowKeepsOnlySurvivingMarks(t)
            records = struct('tag', 'FREESA', 'payload', uint8(255), 'id', {1 2 3});
            codes = struct('clsy', 'US', 'ctlh', '1');
            source = nfx.internal.TREStore.fromSnapshots(records, [1 0 0], codes);
            edited = source.remove(1).remove(2).attach(nfx.FREESA(1), 'text');
            [inline, excess] = edited.areas(9713);
            t.verifyEmpty(inline);
            t.verifyEqual(excess, repmat([uint8('FREESA00001') uint8(255)], 1, 2));
            t.verifyEqual(edited.overflowMarkings, codes);
            [extended, user, excess] = edited.modelAreas(99985);
            t.verifyEmpty(extended);
            t.verifyEmpty(user);
            t.verifyEqual(excess, repmat([uint8('FREESA00001') uint8(255)], 1, 2));
            edited = edited.remove(3).attach(nfx.FREESA(9713), 'text');
            [inline, excess] = edited.areas(9713);
            t.verifyEqual(inline, [uint8('FREESA00001') uint8(255)]);
            t.verifyNotEmpty(excess);
            t.verifyEmpty(edited.overflowMarkings.clsy);
            t.verifyEmpty(edited.overflowMarkings.ctlh);
        end

        function remapMultipleOverflowOwners(t)
            [base, image] = fixtureFile(uint8(1));
            generic = nfx.DESSegment(uint8(99), ...
                header=nfx.DESHeader(desid='RAW', desclas='U'));
            image = image.removeTRE(1) + nfx.FREESA(99985);
            file = nfx.File(header=base.header) + image + generic + ...
                (fixtureText() + nfx.FREESA(9713)) + nfx.FREESA(99985);
            input = fullfile(t.folder, 'owners.ntf');
            file.write(input);
            raw = readBytes(input);
            [index, ok] = nfx.internal.indexNITF(raw);
            t.assertTrue(ok);
            % Put text overflow first, file overflow last, and move the
            % image's sole pointer from IXSHD to UDID.
            order = [4 1 3 2];
            table = reshape(raw(401:452), 13, 4);
            raw(401:452) = reshape(table(:, order), 1, []);
            parts = cell(1, 4);
            for k = 1:4
                loc = index.des(k).location;
                parts{k} = raw(loc.headerOffset + 1:loc.dataOffset + loc.dataLength);
                if k > 1
                    parts{k}(31:32) = uint8('US');
                    parts{k}(44) = uint8('0') + uint8(k);
                end
            end
            parts{3}(197:202) = uint8('UDID  ');
            raw(index.des(1).location.headerOffset + 1:end) = [parts{order}];
            raw(index.extended.offset + (-2:0)) = uint8('004');
            raw(index.texts.extended.offset + (-2:0)) = uint8('001');
            raw(index.images.location.dataOffset + (-12:0)) = uint8('0000300300000');
            putBytes(input, raw);
            [file, ok, s] = nfx.File.read(input, readAll=true);
            t.assertTrue(ok, s.message);
            output = fullfile(t.folder, 'copy.ntf');
            file.write(output);
            t.verifyEqual(readBytes(output), raw);

            % Repacking changes the image area but retains its owner.
            file = file.replaceImage(1, file.images + nfx.FREESA(1));
            file.write(output, Overwrite=true);
            parsed = inspectContainer(output);
            t.verifyEqual([parsed.overflow parsed.images.overflow ...
                parsed.texts.overflow], [4 3 1]);
            t.verifyEqual(file.des(3).header.desctlh, '3');
            file = file.replaceImage(1, file.images.removeTRE(1));
            file.write(output, Overwrite=true);
            parsed = inspectContainer(output);
            t.verifyEqual([parsed.overflow parsed.images.overflow ...
                parsed.texts.overflow], [3 0 1]);
            t.verifyEqual(file.des(1).header.desctlh, '4');
            t.verifyEqual(file.des(2), generic);
            t.verifyEqual(file.des(3).header.desctlh, '2');
        end

        function interleavedOverflowPreservesPlacementAndMarkings(t)
            [base, image] = fixtureFile(uint8(1));
            generic = nfx.DESSegment(uint8(99), ...
                header=nfx.DESHeader(desid='RAW', desclas='U'));
            source = nfx.File(header=base.header) + generic + (image + nfx.FREESA(99985));
            filename = fullfile(t.folder, 'des-order.ntf'); source.write(filename);
            raw = readBytes(filename);
            [index, ok] = nfx.internal.indexNITF(raw); t.assertTrue(ok);
            first = index.des(1).location.headerOffset;
            second = index.des(2).location.headerOffset;
            raw(first + 1:end) = [raw(second + 1:end) raw(first + 1:second)];
            raw(392:417) = [raw(405:417) raw(392:404)];
            raw(index.images.extended.offset + (-2:0)) = uint8('001');
            raw(first + (31:32)) = uint8('US');
            raw(first + 44) = uint8('1');
            putBytes(filename, raw);
            [file, ok, status] = nfx.File.read(filename, readAll=true);
            t.assertTrue(ok, status.message);
            t.verifyFalse(status.metadata_complete);
            t.verifyEqual(file.des(1).header.desid, 'TRE_OVERFLOW');
            t.verifyEqual(file.des(1).header.desclsy, 'US');
            t.verifyEqual(file.des(1).header.desctlh, '1');
            t.verifyEqual(file.des(2), generic);
            output = fullfile(t.folder, 'copy.ntf');
            file.write(output);
            t.verifyEqual(readBytes(output), raw);
            % Remove the overflowing attachment. The explicit DES remains.
            image = file.images.removeTRE(file.images.tre_ids(end));
            file = file.replaceImage(1, image);
            t.verifyEqual(file.des, generic);
            file.write(output, Overwrite=true);
            [after, ok, status] = nfx.File.read(output);
            t.assertTrue(ok, status.message);
            t.verifyEqual(after.des, generic);
        end

        function noncanonicalImageFieldIsNotRewrittenSilently(t)
            raw = literalReaderFile(); raw(783:788) = uint8(' 550.0');
            filename = fullfile(t.folder, 'spelling.ntf'); putBytes(filename, raw);
            [file, ok, status] = nfx.File.read(filename, readAll=true);
            t.verifyFalse(ok); t.verifyEqual(status.code, 'MalformedFile');
            t.verifySubstring(status.message, 'Stored image fields');
            t.verifyEmpty(file.images);
        end
    end
end
