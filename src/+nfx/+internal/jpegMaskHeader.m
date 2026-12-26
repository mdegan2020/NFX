function [mask, total] = jpegMaskHeader(data, info, payloadLength)
    %jpegMaskHeader - Size the variable mask records before reading them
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
    require(total <= mask.imdatoff && mask.imdatoff <= payloadLength, ...
        'Invalid blocked image data offset or truncated mask records.');
end

function value = unsigned(bytes)
    value = sum(double(bytes) .* 256 .^ (numel(bytes)-1:-1:0));
end

function require(condition, message)
    if ~condition, error('nfx:JPEGFormat', '%s', message); end
end
