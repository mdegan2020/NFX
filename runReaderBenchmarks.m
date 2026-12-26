function [report, measurements] = runReaderBenchmarks(options)
    %runReaderBenchmarks - Compare checked public NITF reads on one machine
    %   REPORT = runReaderBenchmarks() measures a 1024-square NC image.
    %   REPORT = runReaderBenchmarks(Profile="NPJE", Shape=[1536 4608], ...
    %       Segments=5, Backends=["matlab" "mex"], Threads=[4 8])
    %   generates one reproducible workload and compares warmed timings.
    %   Specify OpenJPEG=EXE for command-line fixture generation without MEX.
    %   Use Corpus=MANIFEST and FileIndex=N for independently prepared data.
    %   [REPORT, MEASUREMENTS] also returns the raw TimeExperiment results.
    %
    %   Setup, sample checks and reporting are outside measurement boundaries.
    %   See tests/interop/README.md for units and measurement limitations.
    arguments
        options.Profile (1,1) string {mustBeMember(options.Profile, ...
            ["NC" "NPJE" "EPJE"])} = "NC"
        options.Shape (1,2) double {mustBeInteger, mustBePositive} = [1024 1024]
        options.Segments (1,1) double {mustBeInteger, mustBePositive, ...
            mustBeLessThanOrEqual(options.Segments, 999)} = 1
        options.OpenJPEG {mustBeTextScalar} = getenv('NFX_OPENJPEG')
        options.EncoderThreads (1,1) double {mustBeInteger, mustBePositive} = 4
        options.Corpus (1,1) string = ""
        options.FileIndex (1,1) double {mustBeInteger, mustBePositive} = 1
        options.Backends (1,:) string {mustBeNonempty, ...
            mustBeMember(options.Backends, ["auto" "matlab" "native" "mex"])} = "auto"
        options.Threads (1,:) double {mustBeNonempty, mustBeInteger, mustBePositive} = 4
        options.Samples (1,1) double {mustBeInteger, mustBePositive} = 5
    end
    root = fileparts(mfilename('fullpath'));
    previous = path;
    restore = onCleanup(@() path(previous));
    addpath(fullfile(root, 'src'), fullfile(root, 'tests', 'performance'), ...
        fullfile(root, 'tests', 'nfx', 'helpers'));
    fixture = matlab.unittest.fixtures.TemporaryFolderFixture;
    fixture.setup();
    cleanup = onCleanup(@() fixture.teardown());
    source = prepareReaderWorkload(fixture.Folder, options);
    jobs = struct;
    jobs.metadata = makeJob(source, "metadata", "auto", 1);
    for backend = unique(options.Backends, 'stable')
        threads = unique(options.Threads, 'stable');
        if backend == "matlab", threads = 1; end
        for n = threads
            for mode = ["first" "all"]
                if mode == "first" && isscalar(source.hashes), continue; end
                key = sprintf('%s_%s_%d', mode, backend, n);
                jobs.(key) = makeJob(source, mode, backend, n);
            end
        end
    end
    names = fieldnames(jobs);
    experiment = matlab.perftest.TimeExperiment.withFixedSampleSize( ...
        options.Samples, NumWarmups=1);
    for k = 1:numel(names)
        job = jobs.(names{k});
        [first, cpu, peak] = initialRead(job);
        parameter = matlab.unittest.parameters.Parameter.fromData( ...
            'job', struct(names{k}, job));
        suite = matlab.unittest.TestSuite.fromClass(?ReaderPerformanceTest, ...
            ExternalParameters=parameter);
        result = run(experiment, suite);
        assert(isscalar(result) && result.Valid, ...
            'benchmark:Invalid', 'No valid measurements for %s.', names{k});
        measurements(k) = result; %#ok<AGROW>
        elapsed = sort(result.Samples.MeasuredTime);
        host = string(result.Samples.Host(1));
        rows(k) = summarize(job, elapsed, first, cpu, peak, host); %#ok<AGROW>
    end
    report = struct2table(rows);
end

function job = makeJob(source, mode, backend, threads)
    job = source;
    job.mode = mode;
    job.backend = backend;
    job.threads = threads;
    job.loaded = false(size(source.hashes));
    job.arguments = {'Backend', char(backend), 'Threads', threads};
    if backend == "mex"
        job.arguments = {'Backend', 'matlab', ...
            'JPEG2000Backend', 'mex', 'JPEG2000Threads', threads};
    end
    if mode == "first"
        job.loaded(1) = true;
        job.arguments(end + (1:2)) = {'readSegment', 1};
    elseif mode == "all"
        job.loaded(:) = true;
        job.arguments(end + (1:2)) = {'readAll', true};
    end
end

function [elapsed, cpu, peak] = initialRead(job)
    args = job.arguments;
    path = job.path;
    startCPU = cputime;
    start = tic;
    [file, ok, status] = nfx.File.read(path, args{:});
    elapsed = toc(start);
    cpu = cputime - startCPU;
    peak = NaN;
    if ispc
        process = System.Diagnostics.Process.GetCurrentProcess();
        peak = double(process.PeakWorkingSet64);
        process.Dispose();
    end
    assert(ok, 'benchmark:Read', '%s', status.message);
    ReaderPerformanceTest.checkResult(job, file);
end

function row = summarize(job, elapsed, first, cpu, peak, host)
    selected = job.loaded;
    samples = prod(job.shape(selected, :), 2);
    bytes = 1 + strcmp(job.classes(selected), 'uint16');
    stored = sum(job.bytes(selected));
    staged = 0;
    decoder = "metadata";
    wavelets = ismember(job.profiles, {'NPJE', 'EPJE'});
    resolved = repmat("matlab", size(selected));
    if job.backend == "native" || ...
            (job.backend == "auto" && nfx.internal.hasNativeReader())
        resolved(~wavelets) = "native";
    end
    if job.backend == "native" || job.backend == "mex" || ...
            (job.backend == "auto" && nfx.internal.hasOpenJPEGMex())
        resolved(wavelets) = "mex";
    else
        staged = sum(job.bytes(selected & wavelets));
    end
    if any(selected)
        decoder = strjoin(unique(resolved(selected), 'stable'), '+');
    end
    profiles = string(job.profiles);
    if any(selected), profiles = profiles(selected); end
    seconds = median(elapsed);
    row = struct('Mode', job.mode, 'Backend', job.backend, 'Threads', job.threads, ...
        'Profile', strjoin(unique(profiles, 'stable'), '+'), ...
        'Rows', job.shape(1, 1), 'Columns', job.shape(1, 2), ...
        'Segments', numel(selected), 'Samples', numel(elapsed), ...
        'First_s', first, 'FirstCPU_s', cpu, 'ProcessPeak_MiB', peak / 2^20, ...
        'Median_s', seconds, 'P95_s', elapsed(ceil(0.95 * numel(elapsed))), ...
        'CV', std(elapsed) / mean(elapsed), ...
        'MSamples_s', sum(samples) / seconds / 1e6, ...
        'Stored_MB_s', stored / seconds / 1e6, ...
        'Decoded_MB_s', sum(samples .* bytes(:)) / seconds / 1e6, ...
        'Staged_MB', staged / 1e6, 'Digest', string(job.digest), ...
        'MATLAB', string(version), 'Machine', host, 'EffectiveBackend', decoder);
end
