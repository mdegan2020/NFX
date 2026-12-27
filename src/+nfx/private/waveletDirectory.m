function [directory, threshold, info] = waveletDirectory(getBytes, spec, maxBytes)
    %waveletDirectory - Check the main header and record physical tile-parts
    % Leave TLM markers out of the retained prefix. Each requested region
    % substitutes its own local tile numbering and part lengths.
    [header, threshold] = readMainHeader(getBytes, spec.total, maxBytes, spec.threshold);
    expected = prod(ceil(spec.dimensions(1:2) / 1024)) * ...
        (1 + 5 * strcmp(spec.profile, 'EPJE'));
    if nfx.internal.warnMemory(3 * numel(header) + 48 * expected, threshold)
        threshold = Inf;
    end
    info = checkJPEG2000Header(parseJPEG2000Header(header), spec.profile);
    require(isequal(info.dimensions, spec.dimensions) && info.precision == spec.precision, ...
        'JPEG2000 geometry disagrees with the image subheader.');
    require(info.main_end == numel(header) && ...
        info.main_end + sum(info.tlm(:, 2)) + 2 == spec.total, ...
        'TLM lengths do not cover the JPEG2000 payload.');
    directory = nfx.internal.emptyImageDirectory();
    directory.prefix = jpeg2000Main(header, info, false, [], []);
    directory.lengths = info.tlm(:, 2).';
    directory.offsets = info.main_end + [0 cumsum(directory.lengths(1:end-1))];
    directory.cost = info.main_end + 2;
end

function [header, threshold] = readMainHeader(getBytes, total, maxBytes, threshold)
    % Length-delimited segments may contain marker-like bytes. Never
    % search for SOT in comment bodies or in compressed sample data.
    require(total >= 6, 'Truncated JPEG2000 header.');
    checkBudget(4, maxBytes);
    parts = {getBytes(0, 2)};
    require(isequal(parts{1}, uint8([255 79])), 'Missing JPEG2000 SOC.');
    at = 2;
    while true
        require(at + 2 <= total - 2, 'Missing JPEG2000 SOT.');
        checkBudget(at + 2, maxBytes);
        marker = getBytes(at, 2);
        if isequal(marker, uint8([255 144])), break; end
        require(marker(1) == 255 && any(marker(2) == [81 82 85 92 100]) && ...
            (at == 2) == (marker(2) == 81), 'Unexpected JPEG2000 main-header marker.');
        require(at + 4 <= total - 2, 'Truncated JPEG2000 marker.');
        checkBudget(at + 4, maxBytes);
        sizeBytes = getBytes(at + 2, 2);
        n = double(sizeBytes) * [256; 1];
        require(n >= 2 && at + 2 + n <= total - 2, 'Invalid JPEG2000 marker length.');
        checkBudget(at + 2 + n, maxBytes);
        % Many comments can make a header larger than the encoded chip.
        % Account for each retained segment and the assembled header.
        if nfx.internal.warnMemory(2 * (at + 2 + n), threshold), threshold = Inf; end
        parts{end+1} = [marker sizeBytes getBytes(at + 4, n - 2)]; %#ok<AGROW>
        at = at + 2 + n;
    end
    header = [parts{:}];
end

function checkBudget(count, maximum)
    if count > maximum, error('nfx:RegionBudget', 'JPEG2000 header exceeds MaxBytes.'); end
end

function require(condition, message)
    if ~condition, error('nfx:JPEG2000Structure', '%s', message); end
end
