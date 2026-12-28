function folder = platformCheckpoints(action, folder)
    %platformCheckpoints - Exchange MAT checkpoints between MATLAB releases
    %   FOLDER = platformCheckpoints("save") creates a fresh local folder.
    %   In a different MATLAB session with the same kit and unchanged paths,
    %   run platformCheckpoints("check", FOLDER). Only use trusted inputs.
    arguments
        action (1,1) string {mustBeMember(action, ["save", "check"])}
        folder (1,1) string = ""
    end
    root = fileparts(mfilename('fullpath'));
    assert(isfile(fullfile(root, 'platform.json')), 'nfx:PlatformFolder', ...
        'Use the extracted qualification kit.');
    oldPath = path;
    restore = onCleanup(@() path(oldPath));
    addpath(fullfile(root, 'src'), fullfile(root, 'tests', 'nfx', 'helpers'));
    assert(strcmpi(which('nfx.File'), fullfile(root, 'src', '+nfx', 'File.m')) && ...
        isempty(which('nfx.internal.readerMex')) && isempty(which('nfx.internal.openjpegMex')), ...
        'nfx:PlatformPath', 'Use only the kit sources in a fresh MATLAB session.');
    if action == "save"
        assert(folder == "", 'nfx:PlatformFolder', 'The producer creates its own folder.');
        parent = fullfile(root, 'artifacts', 'checkpoints');
        if ~isfolder(parent), mkdir(parent); end
        folder = string(tempname(parent));
        mkdir(folder);
    else
        assert(folder ~= "" && isfolder(folder), 'nfx:PlatformFolder', ...
            'Supply the original producer folder.');
    end
    for format = ["-v7" "-v7.3"]
        source = fullfile(folder, "mat" + format);
        if action == "save"
            mkdir(source);
            saveCompatibilityCases(char(source), char(format));
            fprintf('Saved %s on %s in %s\n', format, version, source);
        else
            dest = tempname(char(folder));
            mkdir(dest);
            checkCompatibilityCases(char(source), dest);
            state = load(fullfile(source, 'nfx.mat'), 'producer');
            fprintf('Verified %s from %s on %s. Rewrites in %s\n', ...
                format, state.producer, version, dest);
        end
    end
end
