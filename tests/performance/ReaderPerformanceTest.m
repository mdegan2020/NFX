classdef ReaderPerformanceTest < matlab.perftest.TestCase
    %ReaderPerformanceTest - End-to-end public reads of prepared NITF files
    properties (TestParameter)
        job = {}
    end
    methods (Test)
        function readFile(t, job)
            % Include opening the file, metadata, decoding and object creation.
            args = job.arguments;
            path = job.path;
            if job.mode == "region"
                image = job.image;
                t.startMeasuring();
                [file, ok, status] = image.readRegion(args{:});
                t.stopMeasuring();
            else
                t.startMeasuring();
                [file, ok, status] = nfx.File.read(path, args{:});
                t.stopMeasuring();
            end
            t.assertTrue(ok, status.message);
            ReaderPerformanceTest.checkResult(job, file);
        end
    end
    methods (Static)
        function [name, staged] = decoder(job, file)
            % Resolve the route after sampling, using verified image layouts.
            name = "metadata";
            staged = 0;
            selected = find(job.loaded);
            if isempty(selected), return; end
            resolved = repmat("matlab", size(job.loaded));
            opt = struct('backend', char(job.backend));
            for k = selected
                if ismember(job.profiles{k}, {'NPJE', 'EPJE'})
                    resolved(k) = string(nfx.internal.waveletBackend( ...
                        job.backend, job.mode == "region"));
                    if resolved(k) == "matlab", staged = staged + job.bytes(k); end
                elseif ismember(job.profiles{k}, {'C5', 'M5'})
                    if job.mode == "region", h = job.image.header;
                    else, h = file.images(k).header;
                    end
                    dims = [h.nppbv h.nppbh];
                    whole = dims == 0;
                    shape = job.shape(k, 1:2);
                    dims(whole) = shape(whole);
                    if nfx.internal.useNativeJPEG(opt, dims(1), dims(2))
                        resolved(k) = "native";
                    end
                elseif job.backend == "native" || ...
                        (job.backend == "auto" && nfx.internal.hasNativeReader())
                    resolved(k) = "native";
                end
            end
            name = strjoin(unique(resolved(selected), 'stable'), '+');
        end
        function checkResult(job, file)
            if job.mode == "region"
                assert(~job.image.pixelsLoaded && isa(file, job.classes{job.region(1)}) && ...
                    isequal(size(file, 1:4), job.outputShape) && ...
                    strcmp(readerDigest(file), job.regionHash), ...
                    'benchmark:Region', 'Region does not match the reference.');
                return
            end
            images = file.images;
            assert(isequal([images.pixelsLoaded], job.loaded), ...
                'benchmark:Selection', 'Unexpected loaded image set.');
            for k = find(job.loaded)
                ReaderPerformanceTest.checkImage(job, images(k), k);
            end
        end
        function checkImage(source, image, k)
            profile = 'NC';
            if ~isempty(image.compression)
                profile = image.compression.profile;
            end
            assert(strcmp(profile, source.profiles{k}), ...
                'benchmark:Profile', 'Unexpected compression for image %d.', k);
            data = image.data;
            assert(isequal(size(data, 1:4), source.shape(k, :)) && ...
                isa(data, source.classes{k}) && ...
                strcmp(readerDigest(data), source.hashes{k}), ...
                'benchmark:Pixels', 'Image %d does not match the source.', k);
        end
    end
end
