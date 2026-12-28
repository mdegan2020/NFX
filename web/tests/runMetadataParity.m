function runMetadataParity(options)
    %runMetadataParity - Compare MATLAB and the built Web reader offline
    %   Build web/dist first. Run with Node on PATH. M11=true adds the local
    %   interoperability corpus to the self-contained synthetic checks.
    arguments
        options.M11 (1, 1) logical = false
    end
    folder = fileparts(mfilename('fullpath'));
    root = fileparts(fileparts(folder));
    previous = pwd;
    restoreFolder = onCleanup(@() cd(previous));
    cd(root);
    previousPath = path;
    restorePath = onCleanup(@() path(previousPath));
    addpath(fullfile(root, 'src'));
    for type = ["File" "SENSRB"]
        assert(strcmpi(which("nfx." + type), fullfile(root, 'src', '+nfx', type + ".m")), ...
            'nfx:ParityPath', 'Close any session with another NFX checkout loaded.');
    end
    assert(isfile(fullfile(folder, '..', 'dist', 'nfx.wasm')), ...
        'nfx:ParityBuild', 'Build the Web reader before comparing runtimes.');
    data = fullfile(folder, 'data');
    compare = 'node web/tests/compare.js current web/tests/data/current.json';
    corpus = "";
    if options.M11
        corpus = "tests/data/m11/suite";
        compare = [compare ' tests/data/m11/suite'];
    end
    assert(system('node web/tests/export.js') == 0, ...
        'nfx:ParityExport', 'Cannot generate SENSRB examples.');
    exportMatlabReference(data, fullfile(data, 'current.json'), corpus);
    assert(system(compare) == 0, 'nfx:ParityMismatch', ...
        'See the Node diagnostic for the first SENSRB mismatch.');
end
