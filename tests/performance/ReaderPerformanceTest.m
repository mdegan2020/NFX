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
            t.startMeasuring();
            [file, ok, status] = nfx.File.read(path, args{:});
            t.stopMeasuring();
            t.assertTrue(ok, status.message);
            ReaderPerformanceTest.checkResult(job, file);
        end
    end
    methods (Static)
        function checkResult(job, file)
            images = file.images;
            assert(isequal([images.pixelsLoaded], job.loaded), ...
                'benchmark:Selection', 'Unexpected loaded image set.');
            for k = find(job.loaded)
                profile = 'NC';
                if ~isempty(images(k).compression)
                    profile = images(k).compression.profile;
                end
                assert(strcmp(profile, job.profiles{k}), ...
                    'benchmark:Profile', 'Unexpected compression for image %d.', k);
                data = images(k).data;
                assert(isequal(size(data, 1:4), job.shape(k, :)) && ...
                    isa(data, job.classes{k}) && ...
                    strcmp(readerDigest(data), job.hashes{k}), ...
                    'benchmark:Pixels', 'Image %d does not match the source.', k);
            end
        end
    end
end
