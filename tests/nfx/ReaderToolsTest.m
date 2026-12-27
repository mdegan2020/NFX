classdef ReaderToolsTest < NfxTest
    methods (TestClassSetup)
        function rootPath(t)
            root = fileparts(fileparts(fileparts(mfilename('fullpath'))));
            t.applyFixture(matlab.unittest.fixtures.PathFixture(root));
        end
    end
    methods (Test)
        function enduranceExercisesAllRoutes(t)
            handles = fileHandles();
            stats = runReaderEndurance(Iterations=18, SampleEvery=7, Backends="matlab");
            t.verifyEqual(stats.Iteration, [0; 7; 14; 18]);
            t.verifyEqual(unique(stats.MATLABFiles), numel(handles));
            t.verifyGreaterThan(stats.Iterations_s(2:end), zeros(3, 1));
            t.verifyEqual(fileHandles(), handles);
        end

        function emptyRegionSelection(t)
            t.verifyError(@() runReaderBenchmarks(Shape=[3 4], Modes="region"), ...
                'benchmark:Jobs');
            t.verifyError(@() runReaderBenchmarks(Shape=[3 4], Modes="region", ...
                Regions=[1 1 2 2 4 1]), 'benchmark:Bounds');
        end

        function rejectsMislabelledRegionReference(t)
            [bytes, pixels] = literalJPEG();
            path = fullfile(t.folder, 'chip.ntf');
            putBytes(path, bytes);
            ref = struct('file', 'chip.ntf', 'sha256', readerDigest(path), ...
                'images', struct('rows', 7, 'columns', 11, 'bands', 1, ...
                'frames', 1, 'pixelClass', 'uint16', 'profile', 'NC', ...
                'pixels', readerDigest(pixels)));
            manifest = fullfile(t.folder, 'chip.json');
            run = @() runReaderBenchmarks(Corpus=manifest, Samples=1, ...
                Modes="region", Regions=[1 1 2 3 5 0]);
            putBytes(manifest, uint8(jsonencode(struct('version', 1, 'files', ref))));
            t.verifyError(run, 'benchmark:Profile');
            ref.images.profile = 'C5';
            ref.images.rows = 8;
            putBytes(manifest, uint8(jsonencode(struct('version', 1, 'files', ref))));
            t.verifyError(run, 'benchmark:Pixels');
        end

        function preparedRegionsReportSetupSeparately(t)
            args = {'Shape', [14 9], 'Modes', "region", 'Samples', 1, ...
                'Regions', [1 1 3 2 4 0; 1 8 10 3 9 0]};
            indexed = runReaderBenchmarks(args{:}, IndexImages=true);
            t.verifyEqual(indexed.Indexed, [1; 1]);
            t.verifyGreaterThan(indexed.Index_s(1), 0);
            t.verifyEqual(indexed.Index_s(1), indexed.Index_s(2));
            before = removevars(indexed, {'Indexed', 'Index_s'});
            changes = compareReaderBenchmarks(before, indexed);
            t.verifyEqual(nnz(changes.Decision == "new"), 2);
            t.verifyEqual(nnz(changes.Decision == "missing"), 2);
        end

        function effectiveDecoderUsesStoredPrecision(t)
            [raw, ~, stream] = literalWavelet(11);
            [file, ok, status] = nfx.internal.FileReader.readBytes(raw);
            t.assertTrue(ok, status.message);
            tests = fileparts(fileparts(mfilename('fullpath')));
            t.applyFixture(matlab.unittest.fixtures.PathFixture( ...
                fullfile(tests, 'performance')));
            % Simulate a resolver that can accelerate only 8 or 16 bits.
            folder = fullfile(t.folder, '+nfx', '+internal');
            mkdir(folder);
            putBytes(fullfile(folder, 'waveletBackend.m'), uint8(sprintf([ ...
                'function name = waveletBackend(~, ~, bits)\n' ...
                'if nargin < 3 || any(bits == [8 16]), name = ''native'';\n' ...
                'else, name = ''matlab''; end\nend\n'])));
            t.applyFixture(matlab.unittest.fixtures.PathFixture(t.folder));
            job = struct('mode', "all", 'profiles', {{'NPJE'}}, ...
                'backend', "auto", 'bytes', numel(stream), 'loaded', true);
            [name, staged] = ReaderPerformanceTest.decoder(job, file);
            t.verifyEqual(name, "matlab");
            t.verifyEqual(staged, numel(stream));
            job.mode = "region";
            job.image = file.images;
            [name, staged] = ReaderPerformanceTest.decoder(job, []);
            t.verifyEqual(name, "matlab");
            t.verifyEqual(staged, numel(stream));
        end

        function compareLikeWithLike(t)
            row = struct('Mode', "region", 'Digest', "sample", 'Machine', "host", ...
                'MATLAB', "release", 'Profile', "NC", 'Backend', "auto", ...
                'EffectiveBackend', "matlab", 'Threads', 4, 'Image', 1, ...
                'FirstRow', 1, 'LastRow', 3, 'FirstColumn', 8, 'LastColumn', 10, ...
                'Reduction', 0, 'Median_s', 1, 'P95_s', 2, 'Samples', 25, 'CV', 0.02);
            base = struct2table(repmat(row, 1, 6));
            base.Image = (1:6).';
            next = base;
            next.Median_s(1:3) = [1.25; 0.75; 1.03];
            next.CV(4) = 0.12;
            next.Samples(5) = 2;
            next.FirstRow(6) = 2;
            csv = fullfile(t.folder, 'base.csv');
            writetable(base, csv);
            changes = compareReaderBenchmarks(csv, next);
            t.verifyEqual(changes.Decision, ...
                ["slower"; "faster"; "stable"; "repeat"; "repeat"; "missing"; "new"]);
            t.verifyEqual(changes.MedianChange_pct(1:2), [25; -25]);
            t.verifyEqual(changes.P95Change_pct, [0; 0; 0; 0; NaN; NaN; NaN]);
            t.verifyError(@() compareReaderBenchmarks(base, [next; next]), ...
                'benchmark:Duplicate');
            next = base;
            next.Median_s(1:2) = [1.1; 0.9];
            changes = compareReaderBenchmarks(base, next);
            t.verifyTrue(all(changes.Decision == "stable"));
            next = base;
            next.EffectiveBackend(:) = "native";
            changes = compareReaderBenchmarks(base, next);
            t.verifyEqual(nnz(changes.Decision == "new"), 6);
            t.verifyEqual(nnz(changes.Decision == "missing"), 6);
        end
    end
    methods (Test, TestTags = {'LargeData'})
        function wideFrameReportsActualDecoder(t)
            [bytes, pixels] = literalWideJPEG();
            path = fullfile(t.folder, 'wide.ntf');
            putBytes(path, bytes);
            ref = struct('file', 'wide.ntf', 'sha256', readerDigest(path), ...
                'images', struct('rows', 1, 'columns', 65535, 'bands', 1, ...
                'frames', 1, 'pixelClass', 'uint8', 'profile', 'C5', ...
                'pixels', readerDigest(pixels)));
            manifest = fullfile(t.folder, 'wide.json');
            putBytes(manifest, uint8(jsonencode(struct('version', 1, 'files', ref))));
            stats = runReaderBenchmarks(Corpus=manifest, Samples=1, ...
                Modes=["all" "region"], Regions=[1 1 1 65531 65535 0]);
            t.verifyEqual(stats.EffectiveBackend, ["matlab"; "matlab"]);
            t.verifyTrue(isnan(stats.Stored_MB_s(2)));
            t.verifyEqual(stats.FirstColumn(2), 65531);
        end
    end
end
