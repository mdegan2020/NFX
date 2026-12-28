function entries = publicApi()
    %publicApi - Enumerate public MATLAB declarations for release comparisons
    %   Keep one entry per callable or access right. Compare inventories
    %   with setdiff(old, current) and review any removals. Argument blocks
    %   require separate tests for accepted options, defaults and behavior.
    folder = fileparts(which('nfx.File'));
    files = dir(fullfile(folder, '*.m'));
    entries = strings(0, 1);
    for k = 1:numel(files)
        [~, stem] = fileparts(files(k).name);
        name = "nfx." + stem;
        cls = meta.class.fromName(char(name));
        if isempty(cls)
            entry = sprintf('function %s %d %d', name, nargin(name), nargout(name));
            entries(end + 1, 1) = entry; %#ok<AGROW>
        elseif ~cls.Hidden
            entries = [entries; declarations(cls, name)]; %#ok<AGROW>
        end
    end
    entries = sort(entries);
end

function entries = declarations(cls, name)
    entries = "class " + name;
    if ~cls.Abstract, entries(end + 1, 1) = "concrete " + name; end
    for item = cls.PropertyList(:)'
        if item.Hidden || ~isequal(item.GetAccess, 'public'), continue; end
        key = name + "." + item.Name;
        entries(end + 1, 1) = "get " + key; %#ok<AGROW>
        if item.Constant
            entries(end + 1, 1) = "constant " + key; %#ok<AGROW>
        elseif isequal(item.SetAccess, 'public')
            entries(end + 1, 1) = "set " + key; %#ok<AGROW>
        end
    end
    for item = cls.MethodList(:)'
        if item.Hidden || ~isequal(item.Access, 'public'), continue; end
        kind = "method";
        if item.Static, kind = "static"; end
        entries(end + 1, 1) = sprintf('%s %s.%s %d %d', kind, name, ...
            item.Name, numel(item.InputNames), numel(item.OutputNames)); %#ok<AGROW>
    end
end
