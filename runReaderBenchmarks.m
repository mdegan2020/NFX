function [report, measurements] = runReaderBenchmarks(options)
    %runReaderBenchmarks - Compare checked public NITF reads on one machine
    %   REPORT = runReaderBenchmarks() measures a 1024-square NC image.
    %   REPORT = runReaderBenchmarks(Profile="NPJE", Shape=[1536 4608], ...
    %       Segments=5, Backends=["matlab" "mex" "native"], Threads=[4 8])
    %   generates one reproducible workload and compares warmed timings.
    %   Specify OpenJPEG=EXE for command-line fixture generation without MEX.
    %   Use Corpus=MANIFEST and FileIndex=N for independently prepared data.
    %   Regions=[image firstRow lastRow firstColumn lastColumn reduction]
    %   adds a timed deferred readRegion call per row. Set Modes="region"
    %   to time only those calls. Coordinates are one-based and inclusive.
    %   IndexImages=true prepares each requested deferred image once,
    %   outside timed region calls. Index_s reports its one-time cost.
    %   Use compareReaderBenchmarks to compare two reports.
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
        options.Modes (1,:) string {mustBeNonempty, mustBeMember(options.Modes, ...
            ["metadata" "first" "all" "region"])} = ["metadata" "first" "all" "region"]
        options.Regions (:,6) double {mustBeNonnegative, mustBeInteger} = zeros(0,6)
        options.IndexImages (1,1) logical = false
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
    if any(options.Modes == "metadata")
        jobs.metadata = makeJob(source, "metadata", "auto", 1);
    end
    regions = unique(options.Regions, 'rows', 'stable');
    if any(options.Modes == "region") && ~isempty(regions)
        [file, ok, s] = nfx.File.read(source.path);
        assert(ok, 'benchmark:Metadata', '%s', s.message);
        prepared = file.images;
        setup = zeros(size(prepared));
        refs = repmat(struct('image', [], 'hash', '', 'shape', []), 1, size(regions, 1));
        for r = 1:size(regions,1)
            refs(r) = regionReference(source, file, regions(r,:), fixture.Folder);
            if options.IndexImages
                index = regions(r, 1);
                if ~prepared(index).isIndexed
                    begin = tic;
                    [prepared(index), ok, s] = prepared(index).index();
                    setup(index) = toc(begin);
                    assert(ok && prepared(index).isIndexed, 'benchmark:Index', '%s', s.message);
                end
                refs(r).image = prepared(index);
            end
        end
    else
        regions = zeros(0,6);
    end
    for backend = unique(options.Backends, 'stable')
        threads = unique(options.Threads, 'stable');
        if backend == "matlab", threads = 1; end
        for n = threads
            for mode = ["first" "all"]
                if ~any(options.Modes == mode), continue; end
                if mode == "first" && isscalar(source.hashes) && ...
                        any(options.Modes == "all"), continue; end
                key = sprintf('%s_%s_%d', mode, backend, n);
                jobs.(key) = makeJob(source, mode, backend, n);
            end
            for r = 1:size(regions, 1)
                key = sprintf('region%d_%s_%d', r, backend, n);
                job = makeJob(source, "region", backend, n);
                job.image = refs(r).image;
                job.region = regions(r,:);
                job.indexTime = setup(job.region(1));
                job.indexed = job.image.isIndexed;
                job.regionHash = refs(r).hash;
                job.outputShape = refs(r).shape;
                job.loaded(job.region(1)) = true;
                job.arguments(end+(1:6)) = {'Rows', job.region(2:3), ...
                    'Columns', job.region(4:5), 'Reduction', job.region(6)};
                jobs.(key) = job;
            end
        end
    end
    names = fieldnames(jobs);
    assert(~isempty(names), 'benchmark:Jobs', 'Select at least one benchmark case.');
    experiment = matlab.perftest.TimeExperiment.withFixedSampleSize( ...
        options.Samples, NumWarmups=1);
    for k = 1:numel(names)
        job = jobs.(names{k});
        [first, cpu, peak, decoder, staged] = initialRead(job);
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
        rows(k) = summarize(job, elapsed, first, cpu, peak, host, decoder, staged); %#ok<AGROW>
    end
    report = struct2table(rows);
end

function job = makeJob(source, mode, backend, threads)
    job = source;
    job.mode = mode;
    job.backend = backend;
    job.threads = threads;
    job.loaded = false(size(source.hashes));
    job.region = zeros(1, 6);
    job.indexTime = 0;
    job.indexed = false;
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

function [elapsed, cpu, peak, decoder, staged] = initialRead(job)
    args = job.arguments;
    path = job.path;
    startCPU = cputime;
    start = tic;
    if job.mode == "region"
        [file, ok, status] = job.image.readRegion(args{:});
    else
        [file, ok, status] = nfx.File.read(path, args{:});
    end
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
    [decoder, staged] = ReaderPerformanceTest.decoder(job, file);
end

function row = summarize(job, elapsed, first, cpu, peak, host, decoder, staged)
    selected = job.loaded;
    samples = prod(job.shape(selected, :), 2);
    bytes = 1 + strcmp(job.classes(selected), 'uint16');
    stored = sum(job.bytes(selected));
    if job.mode == "region"
        samples = prod(job.outputShape);
        % A selected subset is reassembled and may omit untouched packets.
        % Neither original stream length nor tile area measures actual I/O.
        stored = NaN;
        if staged > 0, staged = NaN; end
    end
    profiles = string(job.profiles);
    firstImage = 1;
    if any(selected)
        profiles = profiles(selected);
        firstImage = find(selected, 1);
    end
    seconds = median(elapsed);
    row = struct('Mode', job.mode, 'Backend', job.backend, 'Threads', job.threads, ...
        'Profile', strjoin(unique(profiles, 'stable'), '+'), ...
        'Rows', job.shape(firstImage, 1), 'Columns', job.shape(firstImage, 2), ...
        'Segments', numel(selected), 'Samples', numel(elapsed), ...
        'First_s', first, 'FirstCPU_s', cpu, 'ProcessPeak_MiB', peak / 2^20, ...
        'Median_s', seconds, 'P95_s', elapsed(ceil(0.95 * numel(elapsed))), ...
        'CV', std(elapsed) / mean(elapsed), ...
        'MSamples_s', sum(samples) / seconds / 1e6, ...
        'Stored_MB_s', stored / seconds / 1e6, ...
        'Decoded_MB_s', sum(samples .* bytes(:)) / seconds / 1e6, ...
        'Staged_MB', staged / 1e6, 'Digest', string(job.digest), ...
        'MATLAB', string(version), 'Machine', host, 'EffectiveBackend', decoder, ...
        'Image', job.region(1), 'FirstRow', job.region(2), 'LastRow', job.region(3), ...
        'FirstColumn', job.region(4), 'LastColumn', job.region(5), ...
        'Reduction', job.region(6), 'Indexed', double(job.indexed), 'Index_s', job.indexTime);
end
