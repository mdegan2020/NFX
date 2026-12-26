function [value, ok] = readerOptions(options, inherited)
    %readerOptions - Resolve per-call options over retained decoder choices
    % Leave absent fields out of the arguments block defaults. This lets a
    % later Backend or Threads override earlier codec-specific selections.
    if nargin < 2
        inherited = nfx.internal.readerDefaults();
    end
    value = inherited;
    if isfield(options, 'Backend')
        value.backend = options.Backend;
        value.jpeg2000Backend = options.Backend;
        if isText(value.backend) && strcmp(value.backend, 'native')
            value.jpeg2000Backend = 'mex';
        end
    end
    if isfield(options, 'Threads')
        value.threads = options.Threads;
        value.jpeg2000Threads = options.Threads;
    end
    if isfield(options, 'JPEG2000Backend')
        value.jpeg2000Backend = options.JPEG2000Backend;
    end
    if isfield(options, 'JPEG2000Threads')
        value.jpeg2000Threads = options.JPEG2000Threads;
    end
    ok = isText(value.backend) && ...
        any(strcmp(value.backend, {'auto', 'native', 'matlab'})) && ...
        nfx.internal.validJPEG2000Options('auto', value.threads) && ...
        nfx.internal.validJPEG2000Options(value.jpeg2000Backend, value.jpeg2000Threads);
    if ok
        value.backend = char(value.backend);
        value.jpeg2000Backend = char(value.jpeg2000Backend);
    end
end

function ok = isText(value)
    ok = (ischar(value) && isrow(value)) || ...
        (isstring(value) && isscalar(value) && ~ismissing(value));
end
