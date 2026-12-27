classdef (TestTags = {'LargeData'}) ReaderScaleTest < NfxTest
    %ReaderScaleTest - Opt-in host range, allocation and container checks
    methods (Test)
        function lastTileAndFollowingImagePastFourGiB(t)
            path = fullfile(t.folder, 'large.ntf');
            [edge, length] = sparsePair(path);
            info = dir(path);
            t.assertEqual(info.bytes, length);
            t.assertGreaterThan(length, 2^33);
            for backend = ["matlab" "auto"]
                [f, ok, s] = nfx.File.read(path, Backend=backend, ...
                    MaxBytes=2048, MaxPixels=4, readSegment=2);
                t.assertTrue(ok, s.message);
                t.verifyEqual(f.header.fl, length);
                t.verifyEqual(f.images(2).data, uint8(197));
                t.verifyEqual([f.images.pixelsLoaded], [false true]);
                [pixels, ok, s] = f.images(1).readRegion(Rows=[edge-1 edge], ...
                    Columns=[edge-1 edge], MaxBytes=512^2);
                t.assertTrue(ok, s.message);
                t.verifyEqual(pixels, uint8([42 43; 44 45]));
                [~, ok, s] = f.images(1).readRegion(Rows=[edge-1 edge], ...
                    Columns=[edge-1 edge], MaxBytes=512^2-1);
                t.verifyFalse(ok);
                t.verifyEqual(s.code, 'ResourceLimit');
                [partial, ok, s] = f.readAll();
                t.verifyFalse(ok);
                t.verifyEqual(s.code, 'ResourceLimit');
                t.verifyEqual([partial.images.pixelsLoaded], [false true]);
            end
        end

        function manySegmentsAndOverflow(t)
            [base, template] = fixtureFile(uint8(1));
            template = template.removeTRE(1);
            file = nfx.File(header=base.header);
            for k = 1:201
                image = template;
                image.header.iid1 = sprintf('TILE%04d', k);
                image.data = uint8(k);
                if k == 101
                    for n = 1:4, image = image + nfx.FREESA(60000); end
                end
                file = file + image;
            end
            path = fullfile(t.folder, 'many.ntf');
            file.write(path);
            [copy, ok, s] = nfx.File.read(path, readSegment=[201 101 1], MaxPixels=3);
            t.assertTrue(ok, s.message);
            t.verifyEqual(copy.header.clevel, 9);
            t.verifyEqual(find([copy.images.pixelsLoaded]), [1 101 201]);
            t.verifyEqual(copy.images(101).FREESA(4).count, 60000);
            t.verifyEqual(copy.images(201).data, uint8(201));
            t.verifyGreaterThan(copy.header.numdes, 0);
            out = fullfile(t.folder, 'many-copy.ntf');
            copy.write(out, PassThrough=true);
            t.verifyEqual(readerDigest(out), readerDigest(path));
        end

        function largeAllOmittedMask(t)
            % A 75-million-sample image represented by just a BMR and TPXCD.
            path = fullfile(t.folder, 'omitted.ntf');
            [bytes, ~, payload] = literalMaskedJPEG(8, Omit=1:4, Pad=[], TMR=false);
            header = bytes(1:end-numel(payload));
            header(10:11) = uint8('06');
            header(404+(334:349)) = uint8('0000500000015000');
            header(404+(396:411)) = uint8('0150005001000100');
            count = 150 * 50;
            length = 11 + 4 * count;
            prefix = uint8([0 0 floor(length/256) mod(length,256) 0 4 0 0 0 8 23]);
            header(343:354) = uint8(sprintf('%012d', numel(header) + length));
            header(370:379) = uint8(sprintf('%010d', length));
            putBytes(path, [header prefix repmat(uint8(255), 1, 4*count)]);
            [file, ok, s] = nfx.File.read(path, MaxBytes=32000, MaxPixels=4);
            t.assertTrue(ok, s.message);
            [chip, ok, s] = file.images.readRegion(Rows=[100 101], Columns=[200 201]);
            t.assertTrue(ok, s.message);
            t.verifyEqual(chip, repmat(uint8(23), 2));
            out = fullfile(t.folder, 'omitted-copy.ntf');
            file.write(out, PassThrough=true);
            t.verifyEqual(readerDigest(out), readerDigest(path));
            [file, ok, s] = file.readAll(MaxPixels=75000000);
            t.assertTrue(ok, s.message);
            t.verifySize(file.images.data, [5000 15000]);
            t.verifyTrue(all(file.images.data == 23, 'all'));
            t.verifyTrue(all(file.images.padMask(), 'all'));
        end

        function largeUncompressed(t)
            shape = [20000 20000];
            h = nfx.ImageHeader(iid1='LARGENC', idatim='20261214120000', ...
                isclas='U', irep='MONO', icat='VIS');
            base = fixtureFile();
            data = repmat(uint8(mod(1:shape(2), 251)), shape(1), 1);
            data(end, end) = 252;
            file = nfx.File(header=base.header) + nfx.ImageSegment(data, header=h);
            path = fullfile(t.folder, 'raw.ntf');
            file.write(path);
            clear file
            pending = nfx.File.read(path, MaxPixels=1);
            out = fullfile(t.folder, 'raw-copy.ntf');
            pending.write(out, PassThrough=true);
            t.verifyEqual(readerDigest(out), readerDigest(path));
            delete(out);
            [copy, ok, s] = nfx.File.read(path, readAll=true, MaxPixels=prod(shape));
            t.assertTrue(ok, s.message);
            t.verifyEqual(copy.images.data, data);
        end
    end

    methods (Test, TestTags = {'OpenJPEG'})
        function fiveFullResolutionNPJEPlanes(t)
            base = fixtureFile();
            file = nfx.File(header=base.header);
            for k = 1:5
                h = nfx.ImageHeader(iid1=sprintf('PLANE%d', k), ...
                    idatim='20261214120000', isclas='U', irep='MONO', icat='VIS');
                image = nfx.ImageSegment(plane(k), header=h);
                file = file + image.compress(getenv('NFX_OPENJPEG'), Profile="NPJE");
            end
            path = fullfile(t.folder, 'five.ntf');
            file.write(path);
            clear file image
            pending = nfx.File.read(path, MaxPixels=75000000);
            out = fullfile(t.folder, 'rewritten.ntf');
            for pass = [false true]
                pending.write(out, PassThrough=pass);
                t.verifyEqual(readerDigest(out), readerDigest(path));
                t.verifyFalse(any([pending.images.pixelsLoaded]));
                delete(out);
            end
            [copy, ok, s] = nfx.File.read(path, readSegment=[2 5]);
            t.assertTrue(ok, s.message);
            t.verifyEqual([copy.images.pixelsLoaded], [false true false false true]);
            [copy, ok, s] = copy.readAll();
            t.assertTrue(ok && s.pixels_complete, s.message);
            for k = 1:5
                t.verifyEqual(copy.images(k).data, plane(k));
            end
        end
    end
end

function data = plane(k)
    data = repmat(uint16(0:14999), 5000, 1);
    data(:, k) = uint16((1:5000).' + k);
end

function [edge, length] = sparsePair(path)
    % Two independently specified images. Only the final NC block is used.
    % CREATE_NEW with SPARSE avoids writing the almost ten GB gap on NTFS.
    edge = 195 * 512;
    bytes = literalReaderFile();
    file = [bytes(1:379) bytes(364:379) bytes(380:404)];
    first = bytes(405:843);
    last = bytes(405:end);
    length = 420 + 439 + edge^2 + 440;
    file(10:11) = uint8('07');
    file(343:363) = uint8(sprintf('%012d000420002', length));
    file(370:379) = uint8(sprintf('%010d', edge^2));
    first(334:349) = uint8(sprintf('%08d%08d', edge, edge));
    first(392:407) = uint8('0195019505120512');
    last(3:7) = uint8('AFTER');
    last(410:412) = uint8('002');
    flags = javaArray('java.nio.file.OpenOption', 3);
    flags(1) = java.nio.file.StandardOpenOption.CREATE_NEW;
    flags(2) = java.nio.file.StandardOpenOption.SPARSE;
    flags(3) = java.nio.file.StandardOpenOption.WRITE;
    channel = java.nio.channels.FileChannel.open(java.io.File(path).toPath(), flags);
    cleanup = onCleanup(@() channel.close());
    writeRange(channel, 0, [file first]);
    tile = zeros(1, 512^2, 'uint8');
    tile(end + [-513 -512 -1 0]) = [42 43 44 45];
    writeRange(channel, length - 440 - numel(tile), [tile last]);
end

function writeRange(channel, at, bytes)
    buffer = java.nio.ByteBuffer.wrap(typecast(bytes, 'int8'));
    channel.position(int64(at));
    while buffer.hasRemaining(), assert(channel.write(buffer) > 0); end
end
