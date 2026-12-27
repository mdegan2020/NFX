function results = runTests(options)
    %runTests - Run NFX tests with optional implementation coverage
    %   RESULTS = runTests runs class-based unit, byte-oracle, and reader tests.
    %   Image Processing Toolbox is required for the reader round trips.
    %
    %   RESULTS = runTests(Coverage=true) also creates Cobertura and HTML
    %   reports under coverage/nfx. Any failed or incomplete test errors.
    %
    %   RESULTS = runTests(OpenJPEG=ENCODER) includes the optional Windows
    %   OpenJPEG 2.5.4 tests. NFX_OPENJPEG supplies the default executable path.
    %   LargeData=true also includes full-resolution compression tests,
    %   sparse offsets, deterministic region matrices and timing tool checks.
    %   The 20-frame test retains several GB and requires OpenJPEG.
    %   OpenJPEGMex=true includes tests for a built in-memory MEX backend.
    %   Supply both options to include cross-backend interoperability tests.
    %   Corpus=MANIFEST enables local reference files with independent hashes.
    %   NativeReader=true includes standalone C++ reader MEX tests.
    %
    %   See also runtests, matlab.unittest.TestRunner
    arguments
        options.Coverage (1,1) logical = false
        options.OpenJPEG {mustBeTextScalar} = getenv('NFX_OPENJPEG')
        options.OpenJPEGMex (1,1) logical = false
        options.NativeReader (1,1) logical = false
        options.LargeData (1,1) logical = false
        options.Corpus {mustBeTextScalar} = ''
    end
    root = fileparts(mfilename('fullpath'));
    runner = matlab.unittest.TestRunner.withTextOutput;
    suite = matlab.unittest.TestSuite.fromFolder( ...
        fullfile(root, 'tests', 'nfx'), InvalidFileFoundAction='error');
    previous = getenv('NFX_OPENJPEG');
    restoreEnvironment = onCleanup(@() setenv('NFX_OPENJPEG',previous));
    setenv('NFX_OPENJPEG',char(options.OpenJPEG));
    previousCorpus = getenv('NFX_TEST_CORPUS');
    restoreCorpus = onCleanup(@() setenv('NFX_TEST_CORPUS', previousCorpus));
    if strlength(options.Corpus) == 0
        suite = suite.selectIf(~matlab.unittest.selectors.HasTag('ExternalCorpus'));
    else
        assert(isfile(options.Corpus), 'nfx:TestCorpus', 'Missing corpus manifest.');
        entry = dir(options.Corpus);
        setenv('NFX_TEST_CORPUS', fullfile(entry.folder, entry.name));
    end
    if strlength(options.OpenJPEG) == 0
        suite = suite.selectIf(~matlab.unittest.selectors.HasTag('OpenJPEG'));
        fprintf(['Optional OpenJPEG tests excluded; supply ' ...
            'OpenJPEG=ENCODER to include them.\n']);
    end
    if ~options.LargeData
        suite = suite.selectIf(~matlab.unittest.selectors.HasTag('LargeData'));
    end
    if ~options.OpenJPEGMex
        suite = suite.selectIf(~matlab.unittest.selectors.HasTag('OpenJPEGMex'));
    end
    if ~options.NativeReader
        suite = suite.selectIf(~matlab.unittest.selectors.HasTag('NativeReader'));
    end
    if options.Coverage
        output = fullfile(root, 'coverage', 'nfx');
        if ~isfolder(output), mkdir(output); end
        formats = [ ...
            matlab.unittest.plugins.codecoverage.CoberturaFormat( ...
                fullfile(output, 'cobertura.xml')) ...
            matlab.unittest.plugins.codecoverage.CoverageReport( ...
                fullfile(output, 'html'))];
        plugin = matlab.unittest.plugins.CodeCoveragePlugin.forFolder( ...
            fullfile(root, 'src', '+nfx'), IncludingSubfolders=true, ...
            Producing=formats);
        runner.addPlugin(plugin);
    end
    results = runner.run(suite);
    fprintf('\nNFX: %d passed, %d failed, %d incomplete.\n', ...
        nnz([results.Passed]),nnz([results.Failed]),nnz([results.Incomplete]));
    assertSuccess(results);
end
