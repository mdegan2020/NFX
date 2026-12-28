function report = runPlatformTests(options)
    %runPlatformTests - Exercise the extracted MATLAB qualification kit
    %   REPORT = runPlatformTests checks the source archive, runs the
    %   MATLAB-only suite and collects a return ZIP in REPORT.archive.
    %   Coder=true also requests generated MEX execution. A missing
    %   prerequisite leaves REPORT.allRequestedPassed false.
    arguments
        options.LargeData (1, 1) logical = true
        options.Coder (1, 1) logical = false
    end
    root = fileparts(mfilename('fullpath'));
    assert(strcmpi(pwd, root) && isfile(fullfile(root, 'platform.json')), ...
        'nfx:PlatformFolder', 'Start in the extracted qualification folder.');
    parent = fullfile(root, 'artifacts', 'platform');
    if ~isfolder(parent), mkdir(parent); end
    folder = tempname(parent);
    mkdir(folder);
    report = struct('matlab', version, 'release', version('-release'), ...
        'architecture', computer('arch'), 'largeData', options.LargeData, ...
        'coderRequested', options.Coder, 'sourceVerified', false, ...
        'suitePassed', false, 'allRequestedPassed', false, 'archive', [folder '.zip']);
    oldPath = path;
    restore = onCleanup(@() path(oldPath));
    try
        assert(~isMATLABReleaseOlderThan('R2023b'), 'nfx:PlatformRelease', ...
            'The minimum MATLAB target is R2023b.');
        manifest = verifySources(root);
        report.revision = manifest.revision;
        copyfile(fullfile(root, 'platform.json'), folder);
        addpath(fullfile(root, 'src'));
        assertSourceOnly(root);
        report.nfx = nfx.version();
        assert(strcmp(report.nfx, manifest.nfx), 'nfx:PlatformVersion', ...
            'Unexpected NFX version. Use a fresh MATLAB session.');
        report.imageProcessing = ver('images');
        api = publicApi();
        report.publicEntries = numel(api);
        writelines(api, fullfile(folder, 'api.txt'));
        fprintf('Running NFX %s source tests on MATLAB %s...\n', report.nfx, report.matlab);
        output = evalc('[results, problem] = suite(options.LargeData);');
        writeText(fullfile(folder, 'tests.log'), output);
        if ~isempty(problem), rethrow(problem); end
        assertSourceOnly(root);
        report.passed = nnz([results.Passed]);
        report.failed = nnz([results.Failed]);
        report.incomplete = nnz([results.Incomplete]);
        assert(~isempty(results), 'nfx:PlatformEmpty', 'No tests were selected.');
        report.suitePassed = all([results.Passed]);
        report.allRequestedPassed = report.suitePassed && ~options.Coder;
        if options.Coder
            coderRun = runCoderTests();
            copyfile(coderRun.archive, fullfile(folder, 'coder.zip'));
            report.referencePasses = coderRun.referencePasses;
            report.mexPasses = coderRun.mexPasses;
            report.allRequestedPassed = report.suitePassed && ...
                coderRun.allRequestedPassed && coderRun.mexPasses > 0 && ...
                coderRun.mexPasses == coderRun.referencePasses;
        end
        assert(isequal(verifySources(root), manifest), 'nfx:PlatformManifest', ...
            'The source manifest changed during testing.');
        report.sourceVerified = true;
    catch exception
        report.allRequestedPassed = false;
        report.error = exception.identifier;
        report.diagnostic = getReport(exception, 'extended', 'hyperlinks', 'off');
        fprintf(2, '%s\n', report.diagnostic);
    end
    writeText(fullfile(folder, 'results.json'), jsonencode(report, PrettyPrint=true));
    zip(report.archive, {'*'}, folder);
    fprintf('MATLAB suite passed = %d. All requested phases passed = %d.\n%s\n', ...
        report.suitePassed, report.allRequestedPassed, report.archive);
end

function [results, problem] = suite(large)
    results = [];
    problem = [];
    try
        results = runTests(OpenJPEG='', LargeData=large);
    catch exception
        problem = exception;
    end
end

function assertSourceOnly(root)
    for type = ["File" "SENSRB" "version"]
        target = fullfile(root, 'src', '+nfx', type + ".m");
        assert(strcmpi(which("nfx." + type), target), 'nfx:PlatformPath', ...
            'Expected the kit implementation of nfx.%s.', type);
    end
    assert(isempty(which('nfx.internal.readerMex')) && ...
        isempty(which('nfx.internal.openjpegMex')), 'nfx:PlatformPath', ...
        'Start a fresh session without another NFX installation on the path.');
end

function manifest = verifySources(root)
    manifest = jsondecode(fileread(fullfile(root, 'platform.json')));
    assert(manifest.schema == 1 && ~isempty(manifest.files), ...
        'nfx:PlatformManifest', 'Expected a source manifest.');
    entries = manifest.files;
    for k = 1:numel(entries)
        name = entries(k).path;
        assert(~isempty(regexp(name, '^[+A-Za-z0-9_./-]+$', 'once')) && ...
            ~startsWith(name, '/') && ~contains(name, '..'), ...
            'nfx:PlatformManifest', 'Unexpected input path.');
        fid = fopen(fullfile(root, name), 'rb');
        assert(fid >= 0, 'nfx:PlatformSource', 'Missing file %s.', name);
        close = onCleanup(@() fclose(fid));
        bytes = fread(fid, Inf, '*uint8');
        clear close
        digest = java.security.MessageDigest.getInstance('SHA-256');
        digest.update(typecast(bytes(:), 'int8'));
        hex = reshape(dec2hex(typecast(digest.digest(), 'uint8'), 2).', 1, []);
        assert(strcmpi(entries(k).sha256, hex), ...
            'nfx:PlatformSource', 'Changed file %s.', name);
    end
    % Protect test discovery from stale sources after extraction over an old kit.
    list = dir(fullfile(root, '**', '*'));
    known = string({entries.path});
    for k = 1:numel(list)
        if list(k).isdir, continue; end
        path = fullfile(list(k).folder, list(k).name);
        name = strrep(path(numel(root) + 2:end), '\', '/');
        if startsWith(name, 'artifacts/'), continue; end
        [~, ~, ext] = fileparts(name);
        if any(strcmpi(ext, {'.m', '.p', '.mlx', ['.' mexext]}))
            assert(any(known == name), 'nfx:PlatformSource', 'Extra code %s.', name);
        end
    end
end

function writeText(filename, value)
    [fid, message] = fopen(filename, 'w', 'n', 'UTF-8');
    assert(fid >= 0, 'nfx:PlatformWrite', '%s', message);
    close = onCleanup(@() fclose(fid));
    fprintf(fid, '%s\n', value);
end
