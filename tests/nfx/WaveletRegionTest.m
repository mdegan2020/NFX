classdef (TestTags = {'OpenJPEG'}) WaveletRegionTest < NfxTest
    properties
        source
        reference
    end
    properties (TestParameter)
        profile = {'NPJE', 'EPJE'}
        backend = {'matlab', 'auto'}
        allocationError = {'MATLAB:nomem', 'MATLAB:array:SizeLimitExceeded'}
    end
    methods (TestClassSetup)
        function prepare(t)
            encoder = getenv('NFX_OPENJPEG');
            t.assertTrue(isfile(encoder));
            base = fixtureFile();
            t.source = nfx.File(header=base.header);
            t.reference = cell(2, 6);
            folder = t.applyFixture(matlab.unittest.fixtures.TemporaryFolderFixture);
            for k = 1:2
                type = 'uint16'; bands = 1; representation = 'MONO'; progression = 'NPJE';
                if k == 2
                    type = 'uint8'; bands = 3; representation = 'RGB'; progression = 'EPJE';
                end
                shape = [1025 1027 bands]; % One row and three columns at the last tile.
                values = mod((0:prod(shape)-1) * 19 + floor((0:prod(shape)-1) / 13), ...
                    double(intmax(type)) + 1);
                pixels = reshape(cast(values, type), shape);
                h = nfx.ImageHeader(iid1=progression, idatim='20261014120000', ...
                    isclas='U', irep=representation, icat='VIS');
                image = nfx.ImageSegment(pixels, header=h).compress(encoder, Profile=progression);
                t.source = t.source + image;
                filename = fullfile(folder.Folder, [progression '.j2c']);
                putBytes(filename, image.compression.codestream);
                t.reference{k, 1} = pixels;
                for level = 1:5
                    t.reference{k, level + 1} = imread(filename, 'ReductionLevel', level);
                end
            end
        end
    end

    methods (Test)
        function regionsAcrossGrids(t, profile, backend)
            checkRegions(t, profile, backend);
        end

        function indexScopeAndBudgets(t)
            [~, ~, path] = openImage(t, 'NPJE', 'matlab');
            [file, ok, s] = nfx.File.read(path);
            t.assertTrue(ok, s.message);
            images = t.source.images;
            meta = file.header.fl - sum([images.li]);
            cost = [images(1).compression.info.main_end images(2).compression.info.main_end] + 4;
            [f, ok, s] = file.indexImages(2, MaxBytes=cost(2));
            t.assertTrue(ok, s.message);
            t.verifyEqual([f.images.isIndexed], [false true]);
            [f, ok, s] = f.indexImages([2 1], MaxBytes=cost(1));
            t.assertTrue(ok, s.message); t.verifyTrue(all([f.images.isIndexed]));
            [f, ok, s] = file.indexImages([2 1], MaxBytes=sum(cost)-1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit'); t.verifyEqual(s.index, 1);
            t.verifyFalse(any([f.images.isIndexed]));
            [f, ok, s] = nfx.File.read(path, IndexImages=true, MaxBytes=meta+sum(cost));
            t.assertTrue(ok, s.message); t.verifyTrue(all([f.images.isIndexed]));
            t.verifyFalse(any([f.images.pixelsLoaded])); t.verifyFalse(s.pixels_complete);
            [f, ok, s] = nfx.File.read(path, IndexImages=true, MaxBytes=meta+sum(cost)-1);
            t.verifyFalse(ok); t.verifyEqual(s.code, 'ResourceLimit'); t.verifyEmpty(f.images);
            amount = meta + images(1).li + cost(2);
            [f, ok, s] = nfx.File.read(path, IndexImages=true, MaxBytes=amount, readSegment=1);
            t.assertTrue(ok, s.message); t.verifyEqual([f.images.isIndexed], [false true]);
            t.verifyEqual([f.images.pixelsLoaded], [true false]);
            [f, ok, s] = nfx.File.read(path, IndexImages=true, MaxBytes=amount-1, readSegment=1);
            t.verifyFalse(ok); t.verifyEmpty(f.images); t.verifyEqual(s.code, 'ResourceLimit');
            t.verifyWarning(@() file.indexImages(1, MemoryWarningBytes=1), 'nfx:MemoryUsage');
        end

        function indexedTileBudget(t, profile, backend)
            [image, k] = openImage(t, profile, backend);
            info = t.source.images(k).compression.info;
            [im, ok, s] = image.index(MaxBytes=info.main_end + 4);
            t.assertTrue(ok, s.message); t.verifyTrue(im.isIndexed);
            for tile = [0 3]
                first = 1 + (tile == 3) * 1024;
                args = {'Rows', [first first], 'Columns', [first first+2]};
                budget = sum(info.tlm(info.tlm(:, 1) == tile, 2)) + 2;
                [v, ok, s] = im.readRegion(args{:}, MaxBytes=budget);
                t.assertTrue(ok, s.message);
                t.verifyEqual(v, t.reference{k, 1}(first, first:first+2, :));
                [v, ok, s] = im.readRegion(args{:}, MaxBytes=budget-1);
                t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'ResourceLimit');
            end
        end

        function encodedBudgetsAndImmutableSnapshots(t, profile, backend)
            [image, k, path] = openImage(t, profile, backend);
            % Only the bottom right tile intersects these source bounds.
            info = t.source.images(k).compression.info;
            % The main-header scan reads the first SOT marker plus the EOC.
            bytes = info.main_end + 4 + sum(info.tlm(info.tlm(:, 1) == 3, 2));
            t.verifyLessThan(bytes, image.li);
            args = {'Rows', [1025 1025], 'Columns', [1025 1027]};
            [v, ok, s] = image.readRegion(args{:}, MaxBytes=bytes);
            t.assertTrue(ok, s.message);
            t.verifyEqual(v, t.reference{k, 1}(1025, 1025:1027, :));
            [v, ok, s] = image.readRegion(args{:}, MaxBytes=bytes-1);
            t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'ResourceLimit');
            first = info.main_end + 2 + sum(info.tlm(info.tlm(:, 1) == 0, 2));
            [v, ok, s] = image.readRegion(Rows=[2 2], Columns=[2 2], MaxBytes=first);
            t.assertTrue(ok, s.message);
            t.verifyEqual(v, t.reference{k, 1}(2, 2, :));
            [v, ok, s] = image.readRegion(Reduction=5, MaxBytes=image.li-1);
            t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'ResourceLimit');
            t.verifyWarning(@() image.readRegion(args{:}, MemoryWarningBytes=0), ...
                'nfx:MemoryUsage');
            [loaded, ok, s] = image.read();
            t.assertTrue(ok, s.message);
            delete(path);
            target = t.reference{k, 4};
            [v, ok, s] = loaded.readRegion(Reduction=3, JPEG2000Backend=backend, ...
                MaxBytes=1, MaxPixels=numel(target));
            t.assertTrue(ok, s.message);
            t.verifyTrue(s.pixels_complete);
            t.verifyEqual(v, target);
            t.verifyEqual(loaded.readRegion(args{:}, Reduction=3, JPEG2000Backend=backend), ...
                target(end, end, :));
            t.verifyEqual(loaded.compression.codestream, t.source.images(k).compression.codestream);
            loaded.data(1) = 1;
            [v, ok, s] = loaded.readRegion(Reduction=1);
            t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'UnsupportedFeature');
            [v, ok, s] = image.readRegion(args{:});
            t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'IOError');
        end

        function rejectsCorruptStructureInSelectedTiles(t, profile)
            [~, k, path] = openImage(t, profile, 'matlab');
            raw = readBytes(path); idx = nfx.internal.indexNITF(raw);
            base = idx.images(k).location.dataOffset;
            info = t.source.images(k).compression.info;
            part = info.parts(end);
            directory = info.main([info.main.marker] == hex2dec('FF55'));
            targets = [1 12 16 28 directory(1).last part.first + [0 5 9 10 11] ...
                part.last + 2];
            for n = targets
                bytes = raw;
                bytes(base + n) = bitxor(bytes(base + n), uint8(1));
                putBytes(path, bytes);
                [file, ok, s] = nfx.File.read(path);
                t.assertTrue(ok, s.message);
                [v, ok, s] = file.images(k).readRegion(Rows=[1025 1025], Columns=[1025 1025]);
                t.verifyFalse(ok, sprintf('Unexpected success for damaged byte %d.', n));
                t.verifyEmpty(v);
                t.verifyEqual(s.code, 'MalformedFile'); t.verifyEqual(s.index, k);
                t.verifyEqual(s.path, path); t.verifyFalse(s.pixels_complete);
                [indexed, ok, s] = file.images(k).index();
                if n >= part.first && n <= part.last
                    t.assertTrue(ok, s.message);
                    [~, ok, s] = indexed.readRegion(Rows=[1025 1025], Columns=[1025 1025]);
                end
                t.verifyFalse(ok); t.verifyEqual(s.code, 'MalformedFile'); t.verifyEqual(s.index, k);
            end
        end

        function mainHeaderBudgetPrecedesCommentAllocation(t)
            [~, k, path] = openImage(t, 'NPJE', 'matlab');
            raw = readBytes(path); idx = nfx.internal.indexNITF(raw);
            main = t.source.images(k).compression.info.main_end;
            at = idx.images(k).location.dataOffset + main;
            % Replace the first SOT with a long COM followed by an invalid
            % marker. No tile workspace should be requested in this test.
            raw(at + (1:4098)) = [uint8([255 100 16 0 0 1]) repmat(uint8(90), 1, 4092)];
            raw(at + 4099) = 0;
            putBytes(path, raw);
            [f, ok, s] = nfx.File.read(path, Backend='matlab');
            t.assertTrue(ok, s.message);
            args = {'Rows', [1025 1025], 'Columns', [1025 1025]};
            im = f.images(k);
            state = warning('error', 'nfx:MemoryUsage');
            restore = onCleanup(@() warning(state));
            [v, ok, s] = im.readRegion(args{:}, MaxBytes=main+4097, ...
                MemoryWarningBytes=8192);
            t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'ResourceLimit');
            t.verifyError(@() im.readRegion(args{:}, MemoryWarningBytes=8192), ...
                'nfx:MemoryUsage');
            [v, ok, s] = im.readRegion(args{:}, MemoryWarningBytes=Inf);
            t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'MalformedFile');
        end

        function unselectedEntropyIsSkipped(t, profile, backend)
            [~, k, path] = openImage(t, profile, backend);
            raw = readBytes(path); idx = nfx.internal.indexNITF(raw);
            base = idx.images(k).location.dataOffset;
            part = t.source.images(k).compression.info.parts(1);
            raw(base + (part.data_first:part.last)) = 255;
            putBytes(path, raw);
            [file, ok, s] = nfx.File.read(path, JPEG2000Backend=backend);
            t.assertTrue(ok, s.message);
            im = file.images(k);
            [v, ok, s] = im.readRegion(Rows=[1025 1025], Columns=[1027 1027]);
            t.assertTrue(ok, s.message);
            t.verifyEqual(v, t.reference{k, 1}(end, end, :));
            [v, ok, s] = im.readRegion(Rows=[1 3], Columns=[1 3]);
            t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'MalformedFile');
        end

        function originalCloudCodesOnly(t, backend)
            % Changing the category from percentage to binary makes a
            % stored value of 50 invalid. Wavelet overviews can have
            % intermediate values of their own.
            data = repmat(uint8([0 50]), 64, 32);
            h = nfx.ImageHeader(iid1='CLOUDCOVER', idatim='20261014120000', ...
                isclas='U', irep='MONO', icat='CLOUD', isubcat_text='CLDPCT');
            cloud = fixtureAdditionalTRE('CSCCGA');
            cloud.ccg_max_line = 64; cloud.ccg_max_sample = 64;
            image = nfx.ImageSegment(data, header=h) + cloud;
            image = image.compress(getenv('NFX_OPENJPEG'));
            src = nfx.File(header=t.source.header) + image;
            path = fullfile(t.folder, 'cloud.ntf'); src.write(path);
            raw = readBytes(path); idx = nfx.internal.indexNITF(raw);
            at = strfind(char(raw(1:idx.images.location.dataOffset)), 'CLDPCT');
            t.assertNumElements(at, 1);
            raw(at + (0:5)) = uint8(' '); putBytes(path, raw);
            [f, ok, s] = nfx.File.read(path, Backend=backend);
            t.assertTrue(ok, s.message);
            [v, ok, s] = f.images.readRegion(Rows=[1 1], Columns=[2 2]);
            t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'MalformedFile');
            t.verifyEqual(f.images.readRegion(Rows=[1 1], Columns=[1 1]), uint8(0));
            [v, ok, s] = f.images.readRegion(Reduction=1);
            t.assertTrue(ok, s.message);
            t.verifyEqual(v, image.readRegion(Reduction=1, Backend='matlab'));
        end

        function matlabAllocationFailure(t, allocationError)
            [im, ~] = openImage(t, 'NPJE', 'matlab');
            injectIOFailure(t, 'imread', sprintf(['function v=imread(varargin)\n' ...
                'error(''%s'',''Injected allocation failure.'');\nend\n'], allocationError));
            [v, ok, s] = im.readRegion(Rows=[1 10], Columns=[1 10], Reduction=1);
            t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'ResourceLimit');
            t.verifyEqual(s.scope, 'image'); t.verifyFalse(s.pixels_complete);
            [image, ok, s] = im.read();
            t.verifyFalse(ok); t.verifyFalse(image.pixelsLoaded);
            t.verifyEqual(s.code, 'ResourceLimit');
        end

        function selectedCodecAndOverrides(t)
            [im, ~, path] = openImage(t, 'NPJE', 'auto');
            [native, ok, s] = nfx.File.read(path, Backend="native");
            t.assertTrue(ok, s.message);
            injectIOFailure(t, 'imread', sprintf(['function v=imread(varargin)\n' ...
                'error(''MATLAB:UndefinedFunction'',''Codec unavailable.'');\nend\n']));
            [v, ok, s] = im.readRegion(Backend='native', JPEG2000Backend='matlab', Reduction=2);
            t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'MissingDependency');
            [v, ok, s] = native.images(1).readRegion(Reduction=3);
            if nfx.internal.hasNativeReader() || nfx.internal.hasOpenJPEGRegions()
                t.assertTrue(ok, s.message);
                t.verifyEqual(v, t.reference{1, 4});
            else
                t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'MissingDependency');
            end
        end
    end
    methods (Test, TestTags = {'NativeReader'})
        function directNative(t, profile)
            checkRegions(t, profile, 'native');
            k = 1 + strcmp(profile, 'EPJE');
            stream = t.source.images(k).compression.codestream;
            expected = t.reference{k, 3}(253:257, 256:257, :);
            bounds = [253 257 256 257 2];
            n = numel(expected);
            actual = nfx.internal.readerMex('j2k', stream, n, 4, bounds);
            t.verifyEqual(actual, expected);
            [v, code, ~, ~] = nfx.internal.readerMex('j2k', stream, n-1, 4, bounds);
            t.verifyEmpty(v); t.verifyEqual(code, 'ResourceLimit');
            [v, code, ~, ~] = nfx.internal.readerMex('j2k', {stream}, n, 4, bounds);
            t.verifyEmpty(v); t.verifyEqual(code, 'InvalidInput');
            for area = invalidRegions()
                [v, code, ~, ~] = nfx.internal.readerMex('j2k', stream, n, 4, area{1});
                t.verifyEmpty(v); t.verifyEqual(code, 'InvalidInput');
            end
        end
    end
    methods (Test, TestTags = {'OpenJPEGMex'})
        function directOpenJPEG(t, profile)
            t.assertTrue(nfx.internal.hasOpenJPEGRegions(), 'Run buildOpenJPEGMex.');
            checkRegions(t, profile, 'mex');
            k = 1 + strcmp(profile, 'EPJE');
            stream = t.source.images(k).compression.codestream;
            expected = t.reference{k, 4}(3:4, 5:10, :);
            args = {'region', stream, numel(expected), 2};
            bounds = [3 4 5 10 3];
            t.verifyEqual(nfx.internal.openjpegMex(args{:}, bounds), expected);
            for area = invalidRegions()
                t.verifyError(@() nfx.internal.openjpegMex(args{:}, area{1}), ...
                    'nfx:OpenJPEGMexInput');
            end
            args{3} = numel(expected) - 1;
            t.verifyError(@() nfx.internal.openjpegMex(args{:}, bounds), ...
                'nfx:OpenJPEGResourceLimit');
        end
    end
end

function [image, k, path] = openImage(t, profile, backend)
    k = 1 + strcmp(profile, 'EPJE');
    path = fullfile(t.folder, 'regions.ntf');
    t.source.write(path);
    [file, ok, s] = nfx.File.read(path, JPEG2000Backend=backend, JPEG2000Threads=4);
    t.assertTrue(ok, s.message);
    image = file.images(k);
end

function checkRegions(t, profile, backend)
    [image, k] = openImage(t, profile, backend);
    [indexed, ok, s] = image.index();
    t.assertTrue(ok, s.message);
    ranges = [1 1 1 1; 1019 1025 1001 1027; 1025 1025 1025 1027; ...
        500 699 1025 1026; 1025 1025 113 342; 1 1025 1 1027];
    for level = 0:5
        ref = t.reference{k, level + 1};
        for n = 1:size(ranges, 1)
            box = ranges(n, :);
            p = ceil(box / 2^level);
            expected = ref(p(1):p(2), p(3):p(4), :);
            args = {'Rows', box(1:2), 'Columns', box(3:4), 'Reduction', level};
            [v, ok, s] = image.readRegion(args{:}, MaxPixels=numel(expected));
            t.assertTrue(ok, sprintf('%s L%d %s. %s', backend, level, mat2str(box), s.message));
            t.verifyEqual(v, expected);
            t.verifyFalse(s.pixels_complete);
            t.verifyFalse(image.pixelsLoaded);
            t.verifyEmpty(image.compression);
            [chip, ok, s] = indexed.readRegion(args{:}, MaxPixels=numel(expected));
            t.assertTrue(ok, s.message); t.verifyEqual(chip, expected);
            t.verifyFalse(s.pixels_complete); t.verifyTrue(indexed.isIndexed);
            if numel(expected) > 1
                [v, ok, s] = image.readRegion(args{:}, MaxPixels=numel(expected)-1);
                t.verifyFalse(ok); t.verifyEmpty(v); t.verifyEqual(s.code, 'ResourceLimit');
            end
        end
    end
end

function cases = invalidRegions()
    cases = {[1 2 1 2], [0 1 1 1 0], [2 1 1 2 1], [1 5000 1 2 2], ...
        [1 1 1 1 6], [1 1 Inf 1 0], [1 1 1 1 0.5], [1 1 1 1 -1], ...
        sparse([1 1 1 1 1])};
end
