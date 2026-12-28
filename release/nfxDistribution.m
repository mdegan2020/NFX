function nfxDistribution(phase)
    %nfxDistribution - Run one release step in its own disposable MATLAB session
    %   build_release.py stages this helper next to the selected files.
    arguments
        phase (1,1) string {mustBeMember(phase, ["discover", "package", "source", "install"])}
    end
    work = fileparts(mfilename('fullpath'));
    assert(ispc && strcmp(computer('arch'), 'win64'), 'Use a win64 release host.');
    assert(samePath(prefdir, fullfile(work, phase, "prefs")), ...
        'Release steps require isolated preferences.');
    assert(samePath(getenv('NFX_RELEASE_STARTUP'), fullfile(work, 'startup')) && ...
        samePath(pwd, work) && samePath(which('nfxDistribution'), ...
        fullfile(work, 'nfxDistribution.m')), 'Missing private release startup.');
    % The factory path may still include userpath and custom startup folders.
    % Keep only MathWorks installation directories for this disposable process.
    restoredefaultpath
    folders = strsplit(path, pathsep);
    factory = startsWith(folders, [matlabroot filesep], 'IgnoreCase', true);
    path(strjoin(folders(factory), pathsep));
    assert(all(startsWith(strsplit(path, pathsep), [matlabroot filesep], ...
        'IgnoreCase', true)), 'Unexpected user path in the release session.');
    fprintf('Private startup and factory path verified.\n');
    assert(isempty(which('nfx.File')) && isempty(which('nfx.version')), ...
        'An existing NFX installation is on the release path.');
    if phase == "discover"
        discover(work)
        writelines("passed", fullfile(work, "discover.passed"));
        return
    end
    root = fullfile(work, 'NFX');
    info = jsondecode(fileread(fullfile(root, 'release.json')));
    assert(strcmp(info.matlab, version), 'Use the MATLAB build used for qualification.');
    switch phase
        case "package"
            package(work, root, info)
        case "source"
            source = fullfile(work, ['NFX-' info.version '-source']);
            addpath(fullfile(source, 'src'));
            exercise(source, work, info)
        case "install"
            lifecycle(work, info)
    end
    writelines("passed", fullfile(work, phase + ".passed"));
    fprintf('NFX %s passed %s for %s.\n', info.version, phase, info.revision);
end

function discover(work)
    % Discover the exact class totals for both supported qualification runs.
    project = getenv('NFX_RELEASE_ROOT');
    addpath(fullfile(project, 'src'));
    suite = matlab.unittest.TestSuite.fromFolder(fullfile(project, 'tests', 'nfx'), ...
        InvalidFileFoundAction='error');
    counts.matlab = version;
    counts.nfx = classCounts(suite);
    for tag = {'OpenJPEG', 'OpenJPEGMex', 'NativeReader'}
        suite = suite.selectIf(~matlab.unittest.selectors.HasTag(tag{1}));
    end
    counts.source = classCounts(suite);
    writelines(jsonencode(counts), fullfile(work, 'selection.json'));
    fprintf('Discovered %d accelerated and %d source-only tests.\n', ...
        sum([counts.nfx.passed]), sum([counts.source.passed]));
end

function classes = classCounts(suite)
    names = extractBefore(string({suite.Name}), "/");
    [uniqueNames, ~, groups] = unique(names);
    classes = struct('name', cellstr(uniqueNames(:)), ...
        'passed', num2cell(accumarray(groups(:), 1)));
end

function package(work, root, info)
    validateSignatures(root)
    opts = matlab.addons.toolbox.ToolboxOptions(root, info.identifier);
    opts.ToolboxName = "NFX";
    opts.ToolboxVersion = info.toolboxVersion;
    opts.AuthorName = "NFX contributors";
    opts.MinimumMatlabRelease = info.minimumMatlab;
    opts.Summary = "NITF File eXchange for MATLAB";
    opts.Description = "NFX " + string(info.version) + ...
        " reads, creates and edits supported NITF 2.1 imagery and metadata.";
    opts.ToolboxMatlabPath = fullfile(root, 'src');
    opts.ToolboxGettingStartedGuide = fullfile(root, info.gettingStarted);
    opts.OutputFile = fullfile(work, 'dist', ['NFX-' info.version '.mltbx']);
    matlab.addons.toolbox.packageToolbox(opts);

    % Exercise replacement using a disposable older version of this identity.
    % Its single marker must disappear. It has never been distributed.
    fixture = fullfile(work, 'previous');
    mkdir(fullfile(fixture, 'src'));
    writelines("disp('Old NFX fixture')", ...
        fullfile(fixture, 'src', 'nfxPreviousFixture.m'));
    opts = matlab.addons.toolbox.ToolboxOptions(fixture, info.identifier);
    opts.ToolboxName = "NFX";
    opts.ToolboxVersion = "0.98.0";
    opts.ToolboxMatlabPath = fullfile(fixture, 'src');
    opts.OutputFile = fullfile(work, 'previous.mltbx');
    matlab.addons.toolbox.packageToolbox(opts);
end

function lifecycle(work, info)
    location = fullfile(work, 'install', 'addons');
    mkdir(location);
    prefs = settings;
    prefs.matlab.addons.InstallationFolder.TemporaryValue = location;
    assert(samePath(prefs.matlab.addons.InstallationFolder.ActiveValue, location));
    installed = matlab.addons.installedAddons();
    id = string(info.identifier);
    assert(~any(installed.Identifier == id | installed.Name == "NFX"), ...
        'Already installed. Refusing to replace an existing toolbox.');
    candidate = strip(fileread(fullfile(work, 'candidate.txt')));
    item = matlab.addons.install(candidate);
    checkInstalled(item, info, location, work);
    remove(item, location)
    fprintf('Clean installation and removal passed.\n');

    previous = matlab.addons.install(fullfile(work, 'previous.mltbx'));
    assert(previous.Identifier == id && previous.Version == "0.98.0");
    marker = which('nfxPreviousFixture');
    assert(under(marker, location), 'The fixture was installed outside the test folder.');
    item = matlab.addons.install(candidate, 'overwrite');
    assert(isempty(which('nfxPreviousFixture')) && ~isfile(marker), ...
        'The update left files from the previous version.');
    root = checkInstalled(item, info, location, work);
    fprintf('Upgrade from the previous-version fixture passed.\n');
    exercise(root, work, info)
    remove(item, location)
    fprintf('Removal after upgrade passed.\n');
end

function root = checkInstalled(item, info, location, work)
    assert(item.Identifier == string(info.identifier) && item.Enabled && ...
        item.Version == string(info.toolboxVersion));
    installed = matlab.addons.installedAddons();
    assert(nnz(installed.Identifier == item.Identifier) == 1);
    file = which('nfx.File');
    assert(under(file, location), 'The installed path is outside the test folder.');
    root = fileparts(fileparts(fileparts(file)));
    assert(samePath(which('nfx.File'), fullfile(root, 'src', '+nfx', 'File.m')));
    assert(isempty(which('nfxGettingStarted')), 'Examples leaked onto the path.');
    assert(strcmp(nfx.version(), info.version));
    validateSignatures(root)
    % Upgrade and clean install must both preserve every staged byte.
    stage = fullfile(work, 'NFX');
    files = dir(fullfile(stage, '**', '*'));
    for k = 1:numel(files)
        if files(k).isdir, continue; end
        source = fullfile(files(k).folder, files(k).name);
        relative = source(numel(stage) + 2:end);
        target = fullfile(root, relative);
        assert(isfile(target) && isequal(readBytes(source), readBytes(target)), ...
            'Changed or missing installed file %s.', relative);
    end
end

function bytes = readBytes(file)
    fid = fopen(file, 'rb');
    assert(fid >= 0, 'Could not open %s.', file);
    close = onCleanup(@() fclose(fid));
    bytes = fread(fid, Inf, '*uint8');
end

function remove(item, location)
    file = which('nfx.File');
    assert(under(file, location), 'Refusing to remove a different installation.');
    matlab.addons.uninstall(item.Identifier, item.Version);
    installed = matlab.addons.installedAddons();
    assert(~any(installed.Identifier == item.Identifier));
    assert(isempty(which('nfx.File')) && isempty(which('nfx.version')) && ~isfile(file));
end

function exercise(root, work, info)
    main = fullfile(root, 'src', '+nfx', 'File.m');
    assert(samePath(which('nfx.File'), main));
    validateSignatures(root)
    [product, gateways] = nfx.version();
    assert(strcmp(product, info.version));
    assert(~gateways.reader.available && ~gateways.openjpeg.available);
    assert(isempty(which('nfx.internal.readerMex')) && ...
        isempty(which('nfx.internal.openjpegMex')));
    assert(isfile(fullfile(root, 'manuals', 'NFX-MATLAB-Guide.pdf')));
    assert(isfile(fullfile(root, 'manuals', 'NFX-Build.pdf')));
    example = fullfile(root, info.gettingStarted);
    assert(isfile(example));
    run(example)
    fprintf('MATLAB-only read, region and write passed.\n');

    % A separately removable path keeps binaries out of the managed add-on.
    overlay = fullfile(work, ['NFX-' info.version '-win64'], 'src');
    addpath(overlay);
    assert(samePath(which('nfx.File'), main));
    [~, builds] = nfx.version();
    for name = {'reader', 'openjpeg'}
        component = builds.(name{1});
        assert(under(which(['nfx.internal.' name{1} 'Mex']), overlay));
        assert(component.available && strcmp(component.version, product));
    end
    assert(strcmp(builds.reader.info, 'nfx-reader/5'));
    assert(strcmp(builds.openjpeg.info, '2.5.4'));
    run(example)
    samples = reshape(uint16(1:1152), 32, 36);
    image = nfx.ImageSegment(samples, header=nfx.ImageHeader( ...
        iid1='CHECK', idatim='20260915120000', isclas='U', ...
        irep='MONO', icat='VIS'));
    for profile = ["NPJE", "EPJE"]
        encoded = image.compress(Profile=profile, Backend="mex");
        bytes = encoded.compression.codestream;
        for decoder = ["native", "mex", "matlab"]
            pixels = nfx.JPEG2000.decode(bytes, Backend=decoder);
            assert(isequal(samples, pixels));
        end
    end
    fprintf('Both gateways and JPEG2000 profiles passed.\n');
    clear('nfx.internal.readerMex', 'nfx.internal.openjpegMex');
    rmpath(overlay);
    [~, reverted] = nfx.version();
    assert(~reverted.reader.available && ~reverted.openjpeg.available);
    run(example)
    fprintf('MATLAB-only fallback after removing the accelerator path passed.\n');
end

function validateSignatures(root)
    old = path;
    restore = onCleanup(@() path(old));
    addpath(fullfile(root, 'src'));
    filename = fullfile(root, 'src', 'resources', 'functionSignatures.json');
    issues = validateFunctionSignaturesJSON(filename);
    assert(isempty(issues), '%s', evalc('disp(issues)'));
end

function tf = samePath(left, right)
    tf = strcmpi(strrep(left, '/', filesep), strrep(right, '/', filesep));
end

function tf = under(file, location)
    tf = startsWith(file, [location filesep], 'IgnoreCase', true);
end
