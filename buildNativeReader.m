function binary = buildNativeReader(options)
    %buildNativeReader - Build the optional standalone reader and MATLAB MEX
    %   BINARY = buildNativeReader uses the selected Visual C++ 2022 compiler
    %   and CMake, runs native tests, then builds the optional 64-bit MEX.
    %   Use CMake=PATH to specify a different cmake.exe. Generated files stay
    %   under artifacts and the binary goes into src/+nfx/+internal.
    %   The first build fetches pinned libjpeg-turbo and OpenJPEG sources.
    %   See native/README.md for the offline cache locations.
    %
    %   See also buildOpenJPEGMex, nfx.File.read, runTests
    arguments
        options.CMake {mustBeTextScalar} = ''
    end
    compiler = mex.getCompilerConfigurations('C++', 'Selected');
    if ~ispc || ~strcmp(computer('arch'), 'win64') || isempty(compiler) || ...
            ~strcmp(compiler.ShortName, 'MSVCPP170')
        error('nfx:NativeCompiler', ...
            'Use 64-bit Windows and select Visual C++ 2022 with mex -setup C++.');
    end
    root = fileparts(mfilename('fullpath'));
    script = fullfile(root, 'tools', 'buildNativeReader.ps1');
    compilerRoot = regexprep(compiler.Location, '[\\/]+$', '');
    command = ['powershell.exe -NoProfile -ExecutionPolicy Bypass -File ' ...
        quote(script) ' -CompilerRoot ' quote(compilerRoot)];
    if strlength(options.CMake) > 0
        command = [command ' -CMake ' quote(char(options.CMake))];
    end
    [status, output] = system(command);
    fprintf('%s', output);
    if status ~= 0, error('nfx:NativeBuild', 'Native build or tests failed.'); end
    destination = fullfile(root, 'src', '+nfx', '+internal');
    library = fullfile(root, 'artifacts', 'native', 'msvc2022', 'Release');
    clear('nfx.internal.readerMex');
    mex('-R2018a', 'COMPFLAGS=$COMPFLAGS /std:c++17', ...
        ['-I' fullfile(root, 'native', 'include')], ...
        fullfile(root, 'native', 'mex', 'readerMex.cpp'), ...
        fullfile(library, 'nfx_reader.lib'), ...
        fullfile(root, 'artifacts', 'libjpeg-turbo', 'turbo', ...
            'Release', 'turbojpeg-static.lib'), ...
        fullfile(root, 'artifacts', 'openjpeg', 'static-msvc2022', ...
            'bin', 'Release', 'openjp2.lib'), ...
        '-outdir', destination, '-output', 'readerMex');
    binary = fullfile(destination, ['readerMex.' mexext]);
    rehash;
    fprintf('Built %s\n', binary);
end

function value = quote(value)
    if any(value < 32) || any(ismember(value, '"%!^&|<>'))
        error('nfx:NativePath', 'Build paths contain shell metacharacters.');
    end
    value = ['"' value '"'];
end
