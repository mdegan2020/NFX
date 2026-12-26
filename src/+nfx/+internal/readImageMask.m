function mask = readImageMask(data, info)
    %readImageMask - Decode the big-endian JBP 5.13-9 B/P mask table
    % IMDATOFF addresses the first encoded byte in DATA. BMR and TMR
    % offsets count bytes from there. Check lengths before expanding any
    % variable-size fields based on dimensions from the subheader.
    require(numel(data) >= 10, 'Truncated image data mask.');
    n = info.across * info.down;
    mask = struct('imdatoff', unsigned(data(1:4)), ...
        'bmrlnth', unsigned(data(5:6)), 'tmrlnth', unsigned(data(7:8)), ...
        'tpxcdlnth', unsigned(data(9:10)), 'tpxcd', [], 'bmr', [], 'tmr', []);
    lengths = [mask.bmrlnth mask.tmrlnth];
    require(all(ismember(lengths, [0 4])) && any(lengths), ...
        'Expected four-byte block or pad mask records.');
    bits = mask.tpxcdlnth;
    require(bits == info.precision || (bits == 0 && mask.tmrlnth == 0), ...
        'TPXCDLNTH must agree with NBPP when a pad code is present.');
    width = ceil(bits / 8);
    total = 10 + width + n * sum(lengths);
    require(total <= mask.imdatoff && mask.imdatoff <= numel(data), ...
        'Invalid blocked image data offset or truncated mask records.');
    if bits
        code = unsigned(data(11:10 + width));
        if info.justification == 'L'
            code = code / 2 ^ (8 * width - bits);
            fits = mod(code, 2 ^ (bits - info.abpp)) == 0;
        else
            fits = code < 2 ^ info.abpp;
        end
        require(fits && code < 2 ^ bits, 'Invalid pad code precision or justification.');
        mask.tpxcd = code;
    end
    pos = 10 + width;
    missing = double(intmax('uint32'));
    mask.omitted = false(1, n);
    mask.hasPad = false(1, n);
    if mask.bmrlnth
        mask.bmr = records(data, pos, n);
        mask.omitted = mask.bmr == missing;
        pos = pos + n * 4;
    end
    if mask.tmrlnth
        mask.tmr = records(data, pos, n);
        mask.hasPad = mask.tmr ~= missing;
        require(any(mask.hasPad), 'A pad mask must identify at least one padded block.');
        require(~any(mask.omitted & mask.hasPad), ...
            'An omitted block cannot have a pad mask offset.');
    end
end

function value = unsigned(bytes)
    value = sum(double(bytes) .* 256 .^ (numel(bytes)-1:-1:0));
end

function values = records(data, pos, count)
    values = zeros(1, count);
    for i = 1:4
        values = values * 256 + double(data(pos + i:4:pos + 4 * count));
    end
end

function require(condition, message)
    if ~condition, error('nfx:JPEGFormat', '%s', message); end
end
