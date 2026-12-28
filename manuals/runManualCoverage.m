function results = runManualCoverage(options)
    %runManualCoverage - Run instrumented MATLAB tests and record the selection
    %   Add the root and manuals folders to the path. Use the same options
    %   as runTests, excluding Coverage, which this helper always enables.
    %   SourceOnly=true also requires OpenJPEG='', no gateway options,
    %   and the checkout's src on the path with both adapters absent.
    %   The execution record is local and bound to the XML file digest.
    arguments
        options.OpenJPEG {mustBeTextScalar} = getenv('NFX_OPENJPEG')
        options.OpenJPEGMex (1,1) logical = false
        options.NativeReader (1,1) logical = false
        options.LargeData (1,1) logical = false
        options.Corpus {mustBeTextScalar} = ''
        options.SourceOnly (1,1) logical = false
    end
    root = fileparts(fileparts(mfilename('fullpath')));
    assert(strcmpi(which('runTests'), fullfile(root, 'runTests.m')), ...
        'nfx:ManualPath', 'Select runTests from the same NFX checkout.');
    assert(usejava('jvm'), 'nfx:ManualJVM', 'Enable the Java VM for test digests.');
    if options.SourceOnly
        assert(~options.OpenJPEGMex && ~options.NativeReader && ...
            strlength(options.OpenJPEG) == 0, 'nfx:ManualOptions', ...
            'For source-only tests set OpenJPEG='''' and disable both MEX groups.');
        requireSourceOnly(root);
    end
    if options.NativeReader || options.OpenJPEGMex
        oldPath = path;
        restorePath = onCleanup(@() path(oldPath));
        addpath(fullfile(root, 'src'));
    end
    folder = fullfile(root, 'coverage', 'nfx');
    inputs = sources(root);
    binaries = gateways(root, options);
    corpus = '';
    if strlength(options.Corpus) > 0, corpus = digest(options.Corpus); end
    args = namedargs2cell(rmfield(options, 'SourceOnly'));
    results = runTests(args{:}, Coverage=true);
    assertSuccess(results);
    assert(~isempty(results), 'nfx:ManualTests', 'The selection is empty.');

    if options.SourceOnly, requireSourceOnly(root); end
    assert(isequal(inputs, sources(root)) && ...
        isequal(binaries, gateways(root, options)) && ...
        (isempty(corpus) || strcmp(corpus, digest(options.Corpus))), ...
        'nfx:ManualInputs', 'Source or manifest changed during coverage.');
    record = struct('matlab', version, 'arch', computer('arch'), ...
        'passed', nnz([results.Passed]), 'failed', nnz([results.Failed]), ...
        'incomplete', nnz([results.Incomplete]), ...
        'cli', strlength(options.OpenJPEG) > 0, ...
        'codec', options.OpenJPEGMex, 'reader', options.NativeReader, ...
        'large', options.LargeData, 'corpus', corpus, ...
        'source_only', options.SourceOnly, ...
        'report', digest(fullfile(folder, 'cobertura.xml')));
    record.sources = inputs;
    record.gateways = binaries;
    classes = extractBefore(string({results.Name}), "/");
    [names, ~, group] = unique(classes);
    counts = accumarray(group(:), 1);
    record.classes = struct('name', cellstr(names(:)), 'passed', num2cell(counts));
    data = unicode2native(jsonencode(record, PrettyPrint=true), 'UTF-8');
    fid = fopen(fullfile(folder, 'execution.json'), 'wb');
    assert(fid >= 0, 'nfx:ManualIO', 'Cannot create the test execution record.');
    cleanup = onCleanup(@() fclose(fid));
    count = fwrite(fid, data, 'uint8');
    assert(count == numel(data), 'nfx:ManualIO', 'Incomplete test execution record.');
end

function requireSourceOnly(root)
    assert(strcmpi(which('nfx.File'), fullfile(root, 'src', '+nfx', 'File.m')), ...
        'nfx:ManualPath', 'Select the src folder from this checkout.');
    assert(isempty(which('nfx.internal.readerMex')) && ...
        isempty(which('nfx.internal.openjpegMex')), 'nfx:ManualGateway', ...
        'Use a separate source checkout without either NFX MEX adapter.');
end

function hashes = gateways(root, options)
    % Bind optional test selections to the exact binaries loaded on this host.
    hashes = struct();
    for name = {'reader', 'openjpeg'}
        if (strcmp(name{1}, 'reader') && options.NativeReader) || ...
                (strcmp(name{1}, 'openjpeg') && options.OpenJPEGMex)
            gateway = [name{1} 'Mex'];
            filename = fullfile(root, 'src', '+nfx', '+internal', ...
                [gateway '.' mexext]);
            assert(strcmpi(which(['nfx.internal.' gateway]), filename), ...
                'nfx:ManualGateway', 'Select the gateway from this checkout.');
            hashes.(name{1}) = digest(filename);
        end
    end
end

function inputs = sources(root)
    files = {'runTests.m', 'runCoderTests.m', 'exportCoderTests.m', ...
        'compareReaderBenchmarks.m', 'runReaderBenchmarks.m', 'runReaderEndurance.m'};
    for folder = {'src/+nfx', 'tests/nfx', 'tests/performance', 'examples', 'coder-tests'}
        list = dir(fullfile(root, folder{1}, '**', '*.m'));
        for k = 1:numel(list)
            path = fullfile(list(k).folder, list(k).name);
            files{end + 1} = strrep(path(numel(root) + 2:end), '\', '/'); %#ok<AGROW>
        end
    end
    files = sort(files);
    inputs = repmat(struct('path', '', 'sha256', ''), 1, numel(files));
    for k = 1:numel(files)
        inputs(k).path = files{k};
        inputs(k).sha256 = digest(fullfile(root, files{k}));
    end
end

function hex = digest(filename)
    % The JVM is already required by the full interoperability suite.
    fid = fopen(filename, 'rb');
    assert(fid >= 0, 'nfx:ManualIO', 'Cannot read a verification input.');
    cleanup = onCleanup(@() fclose(fid));
    state = java.security.MessageDigest.getInstance('SHA-256');
    info = dir(filename);
    remaining = info.bytes;
    while remaining > 0
        chunk = min(remaining, 2^20);
        bytes = fread(fid, chunk, '*int8');
        assert(numel(bytes) == chunk, 'nfx:ManualIO', ...
            'Short read while hashing %s.', filename);
        state.update(bytes);
        remaining = remaining - chunk;
    end
    hex = lower(reshape(dec2hex(typecast(state.digest(), 'uint8'), 2).', 1, []));
end
