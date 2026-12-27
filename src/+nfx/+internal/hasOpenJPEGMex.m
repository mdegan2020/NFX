function [available, installed, problem] = hasOpenJPEGMex()
    %hasOpenJPEGMex - Probe compatibility before selecting a decoder
    location = which('nfx.internal.openjpegMex');
    installed = ~isempty(location) && exist(location, 'file') == 3;
    available = false;
    problem = '';
    if ~installed, return; end
    try
        available = isequal(nfx.internal.openjpegMex('info'), '2.5.4');
    catch exception
        % A stale binary or missing runtime can prevent even the info call.
        problem = exception.message;
    end
end
