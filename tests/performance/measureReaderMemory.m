function measureReaderMemory()
    %measureReaderMemory - Windows batch entry used by tools/measureReaderMemory.ps1
    job = jsondecode(getenv('NFX_MEMORY_REQUEST'));
    root = fileparts(fileparts(fileparts(mfilename('fullpath'))));
    previous = path;
    restore = onCleanup(@() path(previous));
    addpath(fullfile(root, 'src'), fullfile(root, 'tests', 'nfx', 'helpers'));
    fixture = matlab.unittest.fixtures.TemporaryFolderFixture;
    fixture.setup();
    cleanup = onCleanup(@() fixture.teardown());
    source = prepareReaderWorkload(fixture.Folder, job);
    args = {'Backend', job.Backend, 'Threads', job.Threads};
    if strcmp(job.Backend, 'mex')
        args = {'Backend', 'matlab', 'JPEG2000Backend', 'mex', ...
            'JPEG2000Threads', job.Threads};
    end
    source.mode = string(job.Mode);
    source.backend = string(job.Backend);
    source.loaded = false(size(source.hashes));
    switch job.Mode
        case 'first'
            args(end+(1:2)) = {'readSegment', 1};
            source.loaded(1) = true;
        case 'all'
            args(end+(1:2)) = {'readAll', true};
            source.loaded(:) = true;
        case 'region'
            [file, ok, s] = nfx.File.read(source.path);
            assert(ok, 'benchmark:Metadata', '%s', s.message);
            bounds = job.Region(:).';
            image = file.images(bounds(1));
            args(end+(1:6)) = {'Rows', bounds(2:3), 'Columns', bounds(4:5), ...
                'Reduction', bounds(6)};
        otherwise
            assert(strcmp(job.Mode, 'metadata'));
    end
    p = System.Diagnostics.Process.GetCurrentProcess();
    release = onCleanup(@() p.Dispose());
    stats = struct('Mode', job.Mode, 'Backend', job.Backend, 'Threads', job.Threads, ...
        'Region', job.Region, 'FileIndex', job.FileIndex, 'Digest', source.digest, ...
        'Machine', getenv('COMPUTERNAME'), 'MATLAB', version, 'Before', counters(p));
    start = tic;
    if strcmp(job.Mode, 'region')
        [value, ok, s] = image.readRegion(args{:});
    else
        [value, ok, s] = nfx.File.read(source.path, args{:});
    end
    stats.Seconds = toc(start);
    stats.After = counters(p);
    assert(ok, 'benchmark:Read', '%s', s.message);
    % Full reference decoding and digest checks must not contaminate the peak.
    if source.mode == "region"
        ref = regionReference(source, file, bounds, fixture.Folder);
        source.region = bounds;
        source.image = image;
        source.loaded(bounds(1)) = true;
        source.regionHash = ref.hash;
        source.outputShape = ref.shape;
    end
    ReaderPerformanceTest.checkResult(source, value);
    stats.EffectiveBackend = ReaderPerformanceTest.decoder(source, value);
    stats.PeakIncrease_MiB = stats.After.PeakWorkingSet_MiB - stats.Before.PeakWorkingSet_MiB;
    assert(java.io.File(job.Output).createNewFile(), 'benchmark:Output', ...
        'The measurement output already exists.');
    fid = fopen(job.Output, 'w', 'n', 'UTF-8');
    assert(fid >= 0);
    close = onCleanup(@() fclose(fid));
    json = jsonencode(stats, PrettyPrint=true);
    assert(fprintf(fid, '%s\n', json) >= strlength(json));
    disp(stats);
end

function out = counters(p)
    p.Refresh();
    out = struct('WorkingSet_MiB', double(p.WorkingSet64) / 2^20, ...
        'PeakWorkingSet_MiB', double(p.PeakWorkingSet64) / 2^20, ...
        'Private_MiB', double(p.PrivateMemorySize64) / 2^20);
end
