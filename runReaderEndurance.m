function report = runReaderEndurance(options)
    %runReaderEndurance - Exercise repeat reads and check results and resources
    %   REPORT = runReaderEndurance() cycles independent small NC, C5 and M5
    %   fixtures through public reads, crops and deliberate failures.
    %   REPORT = runReaderEndurance(Corpus="tests/data/jbp/manifest.json", ...
    %       FileIndex=5, Iterations=2000, Backends=["matlab" "auto"])
    %   uses the mixed image file from tests/interop/generate.py.
    %
    %   A warm-up precedes sample zero. Each subsequent row covers one
    %   interval including verification. MATLAB file leaks or incorrect
    %   results fail the run. Process counters include unrelated activity.
    arguments
        options.Iterations (1,1) double {mustBePositive, mustBeInteger} = 1000
        options.SampleEvery (1,1) double {mustBePositive, mustBeInteger} = 100
        options.Backends (1,:) string {mustBeNonempty, ...
            mustBeMember(options.Backends, ["matlab" "auto" "native"])} = "auto"
        options.Threads (1,:) double {mustBeNonempty, mustBeInteger, ...
            mustBePositive, mustBeLessThanOrEqual(options.Threads, 2147483647)} = [1 4]
        options.Corpus (1,1) string = ""
        options.FileIndex (1,1) double {mustBeInteger, mustBePositive} = 1
    end
    root = fileparts(mfilename('fullpath'));
    previous = path;
    restore = onCleanup(@() path(previous));
    addpath(fullfile(root, 'src'), fullfile(root, 'tests', 'performance'), ...
        fullfile(root, 'tests', 'nfx', 'helpers'));
    fixture = matlab.unittest.fixtures.TemporaryFolderFixture;
    fixture.setup();
    cleanup = onCleanup(@() fixture.teardown());
    folder = fixture.Folder;
    before = fileHandles();
    sources = prepare(folder, options);
    broken = fullfile(folder, 'damaged.ntf');
    bytes = literalJPEG(12);
    bytes(end) = 0;
    putBytes(broken, bytes);
    count = sum(cellfun(@(s) numel(s.hashes), sources));
    % Warm each route before collecting resource baselines.
    for mode = options.Backends
        for k = 1:count
            [source, index] = select(sources, k);
            exercise(source, index, 1, mode, options.Threads(end), broken);
            exercise(source, index, 3, mode, options.Threads(end), broken);
        end
        exercise(source, index, 5, mode, options.Threads(1), broken);
    end
    assert(isequal(before, fileHandles()), 'endurance:Files', ...
        'A descriptor was left open during setup.');
    files = dir(folder);
    steps = unique([0:options.SampleEvery:options.Iterations options.Iterations]);
    rows = repmat(sample(0, 0, 0), 1, numel(steps));
    for j = 2:numel(steps)
        start = tic;
        for k = steps(j-1):steps(j)-1
            [source, index] = select(sources, mod(k, count) + 1);
            cycle = floor(k / count);
            action = mod(cycle, 6);
            backend = options.Backends(1 + mod(floor(cycle / 6), numel(options.Backends)));
            threads = options.Threads(1 + mod(k + floor(cycle / ...
                (6 * numel(options.Backends))), numel(options.Threads)));
            exercise(source, index, action, backend, threads, broken);
        end
        seconds = toc(start);
        assert(isequal(before, fileHandles()), 'endurance:Files', ...
            'MATLAB file handles changed by iteration %d.', steps(j));
        nowFiles = dir(folder);
        assert(isequal({files.name}, {nowFiles.name}), 'endurance:Scratch', ...
            'Fixture directory contents changed at iteration %d.', steps(j));
        rows(j) = sample(steps(j), seconds, (steps(j) - steps(j-1)) / seconds);
    end
    report = struct2table(rows);
end

function sources = prepare(folder, options)
    if strlength(options.Corpus) > 0
        sources = {prepareReaderWorkload(folder, options)};
    else
        [c5, first] = literalJPEG(12, Size=[29 45], Block=[13 17], RestartRows=2);
        [m5, second] = literalMaskedJPEG(8, Bands=3);
        raw = {literalReaderFile(), c5, m5};
        pixels = {uint8(197), first, second};
        sources = cell(1, 3);
        for k = 1:3
            path = fullfile(folder, sprintf('literal%d.ntf', k));
            putBytes(path, raw{k});
            sources{k} = struct('path', path, 'hashes', {{readerDigest(pixels{k})}}, ...
                'shape', size(pixels{k}, 1:4), 'classes', {{class(pixels{k})}});
        end
    end
    for k = 1:numel(sources)
        s = sources{k};
        [s.file, ok, status] = nfx.File.read(s.path);
        assert(ok, 'endurance:Header', '%s', status.message);
        s.chips = cell(1, numel(s.hashes));
        for n = 1:numel(s.hashes)
            [loaded, ok, status] = s.file.images(n).read(Backend="matlab");
            assert(ok, 'endurance:Reference', '%s', status.message);
            checkImage(s, loaded, n);
            data = loaded.data;
            s.chips{n} = data(max(1, end-15):end, max(1, end-20):end, :, :);
            clear loaded data
        end
        sources{k} = s;
    end
end

function [source, index] = select(sources, index)
    for k = 1:numel(sources)
        source = sources{k};
        if index <= numel(source.hashes), return; end
        index = index - numel(source.hashes);
    end
end

function exercise(s, index, action, backend, threads, broken)
    args = {'Backend', backend, 'Threads', threads};
    switch action
        case 0
            [file, ok, status] = nfx.File.read(s.path, args{:});
            assert(ok && ~status.pixels_complete && ~any([file.images.pixelsLoaded]));
        case 1
            [file, ok, status] = s.file.readSegment(index, args{:});
            assert(ok && isequal([file.images.pixelsLoaded], ...
                (1:numel(s.hashes)) == index), 'endurance:Selection', '%s', status.message);
            checkImage(s, file.images(index), index);
        case 2
            [file, ok, status] = nfx.File.read(s.path, args{:}, readAll=true);
            assert(ok && status.pixels_complete && numel(file.images) == numel(s.hashes), ...
                'endurance:Read', '%s', status.message);
            for n = 1:numel(s.hashes), checkImage(s, file.images(n), n); end
        case 3
            dims = s.shape(index, :);
            expected = s.chips{index};
            [chip, ok, status] = s.file.images(index).readRegion(args{:}, ...
                Rows=[max(1, dims(1)-15) dims(1)], Columns=[max(1, dims(2)-20) dims(2)]);
            assert(ok && isequal(chip, expected) && isa(chip, class(expected)), ...
                'endurance:Region', '%s', status.message);
        case 4
            [file, ok, status] = nfx.File.read(s.path, args{:}, readAll=true, MaxBytes=1);
            assert(~ok && isempty(file.images) && strcmp(status.code, 'ResourceLimit'));
        case 5
            [file, ok, status] = nfx.File.read(broken, args{:}, readAll=true);
            assert(~ok && isempty(file.images) && strcmp(status.code, 'MalformedFile'));
    end
    assert(~any([s.file.images.pixelsLoaded]));
end

function checkImage(s, image, index)
    assert(image.pixelsLoaded && isa(image.data, s.classes{index}) && ...
        isequal(size(image.data, 1:4), s.shape(index, :)) && ...
        strcmp(readerDigest(image.data), s.hashes{index}), ...
        'endurance:Pixels', 'Sample mismatch for segment %d of %s.', index, s.path);
end

function row = sample(iteration, seconds, rate)
    row = struct('Iteration', iteration, 'Interval_s', seconds, ...
        'Iterations_s', rate, 'MATLABFiles', numel(fileHandles()), ...
        'Private_MiB', NaN, 'WorkingSet_MiB', NaN, 'Handles', NaN, 'Threads', NaN);
    if ispc
        p = System.Diagnostics.Process.GetCurrentProcess();
        release = onCleanup(@() p.Dispose());
        p.Refresh();
        row.Private_MiB = double(p.PrivateMemorySize64) / 2^20;
        row.WorkingSet_MiB = double(p.WorkingSet64) / 2^20;
        row.Handles = double(p.HandleCount);
        row.Threads = double(p.Threads.Count);
    end
end
