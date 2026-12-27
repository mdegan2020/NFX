function changes = compareReaderBenchmarks(baseline, current, options)
    %compareReaderBenchmarks - Match checked reader timings on one machine
    %   CHANGES = compareReaderBenchmarks(BASE, CURRENT) accepts tables from
    %   runReaderBenchmarks or CSV paths. Percent changes are positive for
    %   slower reads. Decisions use the median only. A high coefficient of
    %   variation or too few samples prompts a repeat. P95 changes need at
    %   least 20 measurements in each run. No timing fails a functional test.
    arguments
        baseline
        current
        options.Threshold (1,1) double {mustBeFinite, mustBeNonnegative} = 0.10
        options.MaxCV (1,1) double {mustBeFinite, mustBeNonnegative} = 0.10
        options.MinSamples (1,1) double {mustBeInteger, mustBePositive} = 5
    end
    fields = {'Digest', 'Machine', 'MATLAB', 'Mode', 'Profile', 'Backend', ...
        'EffectiveBackend', 'Threads', 'Image', 'FirstRow', 'LastRow', ...
        'FirstColumn', 'LastColumn', 'Reduction', 'Indexed'};
    a = normalize(baseline, fields);
    b = normalize(current, fields);
    a.Properties.VariableNames(end-3:end) = {'Base_s', 'BaseP95_s', 'BaseCV', 'BaseN'};
    b.Properties.VariableNames(end-3:end) = {'Current_s', 'CurrentP95_s', 'CurrentCV', 'CurrentN'};
    changes = outerjoin(a, b, Keys=fields, MergeKeys=true, Type='full');
    ratio = changes.Current_s ./ changes.Base_s - 1;
    changes.MedianChange_pct = 100 * ratio;
    tails = changes.CurrentN >= 20 & changes.BaseN >= 20;
    changes.P95Change_pct = nan(height(changes), 1);
    changes.P95Change_pct(tails) = 100 * ...
        (changes.CurrentP95_s(tails) ./ changes.BaseP95_s(tails) - 1);
    decision = repmat("stable", height(changes), 1);
    decision(changes.Current_s > changes.Base_s * (1 + options.Threshold)) = "slower";
    decision(changes.Current_s < changes.Base_s * (1 - options.Threshold)) = "faster";
    decision(changes.CurrentCV > options.MaxCV | changes.BaseCV > options.MaxCV | ...
        changes.CurrentN < options.MinSamples | changes.BaseN < options.MinSamples) = "repeat";
    decision(isnan(changes.Current_s)) = "missing";
    decision(isnan(changes.Base_s)) = "new";
    changes.Decision = decision;
end

function out = normalize(input, fields)
    if ~istable(input), input = readtable(input, TextType='string'); end
    % Older region reports predate optional indexing.
    if ~ismember('Indexed', input.Properties.VariableNames)
        input.Indexed = zeros(height(input), 1);
    end
    required = [fields {'Median_s', 'P95_s', 'CV', 'Samples'}];
    assert(~isempty(input) && all(ismember(required, input.Properties.VariableNames)), ...
        'benchmark:Columns', 'Use a nonempty current-format reader benchmark report.');
    out = input(:, required);
    out.Indexed = double(out.Indexed);
    assert(all(ismember(out.Indexed, [0 1])), ...
        'benchmark:Values', 'Expected a zero or one index flag.');
    for k = 1:7, out.(fields{k}) = string(out.(fields{k})); end
    assert(~any(ismissing(out), 'all') && all(isfinite(out{:,8:end}), 'all') && ...
        all(out.Median_s > 0 & out.P95_s > 0 & out.CV >= 0 & out.Samples >= 1), ...
        'benchmark:Values', 'Expected complete finite measurements and identifiers.');
    assert(height(unique(out(:,fields), 'rows')) == height(out), ...
        'benchmark:Duplicate', 'A benchmark selection occurs more than once.');
end
