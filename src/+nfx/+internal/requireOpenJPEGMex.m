function requireOpenJPEGMex()
    %requireOpenJPEGMex - Require the pinned optional native backend
    [available, installed, problem] = nfx.internal.hasOpenJPEGMex();
    if available, return; end
    if ~installed
        error('nfx:OpenJPEGMexMissing', ...
            'Run buildOpenJPEGMex, or use the existing executable/MATLAB backend.');
    elseif ~isempty(problem)
        error('nfx:OpenJPEGMexMissing', ...
            'Cannot load the OpenJPEG MEX. Run buildOpenJPEGMex. %s', problem);
    end
    error('nfx:OpenJPEGMexVersion', ...
        'Rebuild the MEX backend with pinned OpenJPEG 2.5.4.');
end
