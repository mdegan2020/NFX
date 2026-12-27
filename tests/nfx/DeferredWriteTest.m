classdef DeferredWriteTest < NfxTest
    %DeferredWriteTest - Default full validation and structural transfer
    properties (TestParameter)
        pass = {false, true}
        encoding = {'C5', 'BMR', 'TMR', 'omitted'}
        backend = {'matlab', 'auto'}
    end
    methods (Test)
        function singleDecodeBudgetAndMixedValues(t, backend)
            [path, out, original] = makeImages(t.folder);
            [f, ok, s] = nfx.File.read(path, MaxPixels=35, Backend=backend);
            t.assertTrue(ok, s.message);
            [~, ok, s] = f.readAll();
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
            f.write(out);
            t.verifyEqual(readBytes(out), readBytes(path));
            t.verifyFalse(any([f.images.pixelsLoaded]));
            mixed = f.readSegment(2);
            im = mixed.images(2); im.data = uint16(17 * ones(5, 7));
            mixed = mixed.replaceImage(2, im);
            im = mixed.images(3); im.header.icom = 'Metadata only';
            mixed = mixed.replaceImage(3, im);
            for mode = [true false]
                mixed.write(out, Overwrite=true, PassThrough=mode);
                [copy, ok, s] = nfx.File.read(out, readAll=true);
                t.assertTrue(ok, s.message);
                t.verifyEqual(copy.images(1).data, original.images(1).data);
                t.verifyEqual(copy.images(2).data, uint16(17 * ones(5, 7)));
                t.verifyEqual(copy.images(3).data, original.images(3).data);
                t.verifyEqual(strtrim(copy.images(3).header.icom), 'Metadata only');
                t.verifyEqual(copy.texts.data, original.texts.data);
                t.verifyEqual(copy.des.data, original.des.data);
            end
            t.verifyEqual([mixed.images.pixelsLoaded], [false true false]);
        end

        function reblockAndRecomputePrecision(t)
            [f, im] = fixtureFile();
            im.header.abpp = 16;
            f = f.replaceImage(1, im);
            path = fullfile(t.folder, 'original.ntf'); f.write(path);
            out = fullfile(t.folder, 'reblock.ntf');
            for width = [7 8]
                input = nfx.File.read(path);
                im = input.images; im.header.nppbh = width; im.header.nppbv = 5;
                im.header.abpp = NaN;
                input = input.replaceImage(1, im);
                t.verifyEqual(input.header.li, width * 10);
                t.verifyError(@() input.write(out, PassThrough=true), 'nfx:PassThrough');
                t.verifyError(@() input.write(out, MaxBytes=f.header.li-1), 'nfx:ReadPixels');
                [~, ok, s] = input.readAll(MaxBytes=f.header.li-1);
                t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit');
                input.write(out, MaxBytes=f.header.li, Overwrite=true);
                [copy, ok, s] = nfx.File.read(out, readAll=true);
                t.assertTrue(ok, s.message);
                t.verifyEqual(copy.images.header.abpp, 9);
                t.verifyEqual(copy.header.li, width * 10);
                t.verifyEqual(copy.header.fl, input.header.fl);
                t.verifyEqual(copy.images.data, f.images.data);
                t.verifyEqual(copy.images.header.nppbh, width);
            end
        end

        function interpretationChangesRequireStrictWrite(t)
            [path, out] = makeImages(t.folder);
            f = nfx.File.read(path);
            changes = {'pjust', 'L'; 'abpp', NaN; 'abpp', 10; ...
                'nppbh', 2; 'isubcat', 500; 'icat', 'IR'};
            for k = 1:size(changes, 1)
                im = f.images(1); im.header.(changes{k, 1}) = changes{k, 2};
                copy = f.replaceImage(1, im);
                t.verifyError(@() copy.write(out, PassThrough=true), 'nfx:PassThrough');
                t.verifyFalse(isfile(out));
            end
            im = f.images(1); im.header.abpp = 8;
            edited = f.replaceImage(1, im);
            t.verifyError(@() edited.write(out), 'nfx:ReadPixels');
            t.verifyFalse(isfile(out));
        end

        function sourceAndDestinationProtection(t, pass)
            [path, out] = makeImages(t.folder);
            original = readBytes(path);
            f = nfx.File.read(path, IndexImages=true);
            t.verifyError(@() f.write(path, PassThrough=pass), 'nfx:Exists');
            f.write(path, Overwrite=true, PassThrough=pass);
            t.verifyEqual(readBytes(path), original);
            f = nfx.File.read(path);
            putBytes(out, uint8(123));
            putBytes(path, [original 0]);
            t.verifyError(@() f.write(out, Overwrite=true, PassThrough=pass), 'nfx:ReadPixels');
            t.verifyEqual(readBytes(out), uint8(123));
            delete(path);
            t.verifyError(@() f.write(out, Overwrite=true, PassThrough=pass), 'nfx:ReadPixels');
            t.verifyEqual(readBytes(out), uint8(123));
            t.verifyEmpty(dir(fullfile(t.folder, '*.nfx-part')));
        end

        function badPaddingLateInOutput(t, pass)
            [path, out, original] = makeImages(t.folder);
            bytes = readBytes(path);
            at = original.header.hl + sum(original.header.lish + original.header.li);
            bytes(at) = 1; putBytes(path, bytes);
            putBytes(out, uint8(111));
            f = nfx.File.read(path);
            t.assertNumElements(f.images, 3);
            t.verifyError(@() f.write(out, Overwrite=true, PassThrough=pass), 'nfx:ReadPixels');
            t.verifyEqual(readBytes(out), uint8(111));
            t.verifyEmpty(dir(fullfile(t.folder, '*.nfx-part')));
        end

        function budgetsAndWarnings(t, pass)
            [path, out] = makeImages(t.folder);
            f = nfx.File.read(path, MaxPixels=1);
            limit = sum(f.header.li);
            if ~pass
                t.verifyError(@() f.write(out), 'nfx:ReadPixels');
            else
                f.write(out, PassThrough=true);
                t.verifyEqual(readBytes(out), readBytes(path));
            end
            opts = {'Overwrite', true, 'MaxPixels', 35, 'PassThrough', pass};
            t.verifyError(@() f.write(out, opts{:}, MaxBytes=limit-1), 'nfx:ReadPixels');
            t.verifyError(@() f.write(out, opts{:}, MaxBytes=Inf), 'nfx:Invalid');
            t.verifyError(@() f.write(out, opts{:}, MemoryWarningBytes=-1), 'nfx:Invalid');
            t.verifyWarning(@() f.write(out, opts{:}, MaxBytes=limit, ...
                MemoryWarningBytes=1), 'nfx:MemoryUsage');
            t.verifyEqual(readBytes(out), readBytes(path));
            t.verifyWarningFree(@() f.write(out, opts{:}, MemoryWarningBytes=Inf));
        end

        function narrowPaddedBlockWorkspace(t)
            [base, im] = fixtureFile(zeros(65535, 1, 'uint8'));
            im.header.nppbh = 1; im.header.nppbv = 8192;
            source = nfx.File(header=base.header) + im;
            path = fullfile(t.folder, 'narrow.ntf'); source.write(path);
            out = fullfile(t.folder, 'copy.ntf');
            file = nfx.File.read(path);
            t.verifyWarning(@() file.write(out, PassThrough=true, ...
                MemoryWarningBytes=2^18), 'nfx:MemoryUsage');
            t.verifyEqual(readBytes(out), readBytes(path));
        end

        function shortPayloadWriteCleansUp(t)
            path = fullfile(t.folder, 'masked.ntf');
            putBytes(path, literalMaskedJPEG());
            out = fullfile(t.folder, 'output.ntf'); putBytes(out, uint8(99));
            f = nfx.File.read(path);
            before = fileHandles();
            injectIOFailure(t, 'fwrite', sprintf([ ...
                'function n=fwrite(fid,bytes,varargin)\n' ...
                'if numel(bytes)==%d, n=0; return; end\n' ...
                'n=builtin(''fwrite'',fid,bytes,varargin{:});\nend\n'], f.images.li));
            t.verifyError(@() f.write(out, PassThrough=true, Overwrite=true), 'nfx:WriteFailed');
            t.verifyEqual(readBytes(out), uint8(99));
            t.verifyEqual(fileHandles(), before);
            t.verifyEmpty(dir(fullfile(t.folder, '*.nfx-part')));
        end

        function predictiveByteIdentityAndFraming(t, encoding)
            switch encoding
                case 'C5'
                    bytes = literalJPEG(8, Bands=3, Size=[11 17], Block=[4 6]);
                case 'BMR'
                    bytes = literalMaskedJPEG(12, Gap=7);
                case 'TMR'
                    bytes = literalMaskedJPEG(8, Omit=[], BMR=false);
                otherwise
                    bytes = literalMaskedJPEG(8, Omit=1:4, Pad=[], TMR=false, Gap=7);
            end
            path = fullfile(t.folder, 'lossless.ntf'); putBytes(path, bytes);
            out = fullfile(t.folder, 'copy.ntf');
            [f, ok, s] = nfx.File.read(path, MaxPixels=1, IndexImages=true);
            t.assertTrue(ok, s.message);
            f.write(out, PassThrough=true);
            t.verifyEqual(readBytes(out), bytes);
            t.verifyTrue(f.images.isIndexed);
            t.verifyFalse(f.images.pixelsLoaded);
            if strcmp(encoding, 'omitted'), return; end
            % A direct M5 mask cannot vouch for the final frame.
            bytes(end) = 0;
            putBytes(path, bytes);
            [f, ok, s] = nfx.File.read(path);
            t.assertTrue(ok, s.message);
            t.verifyError(@() f.write(out, Overwrite=true, PassThrough=true), 'nfx:ReadPixels');
            t.verifyNotEqual(readBytes(out), bytes);
            t.verifyEmpty(dir(fullfile(t.folder, '*.nfx-part')));
        end
    end
end

function [path, out, file] = makeImages(folder)
    [base, im] = fixtureFile();
    text = fixtureText('Keep this text');
    des = nfx.DESSegment(uint8('support bytes'), ...
        header=nfx.DESHeader(desid='TEST', desclas='U'));
    file = nfx.File(header=base.header) + im + im + im + text + des;
    path = fullfile(folder, 'source.ntf'); file.write(path);
    out = fullfile(folder, 'copy.ntf');
end
