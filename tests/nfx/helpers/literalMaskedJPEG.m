function [bytes, pixels, stream, pads, offsets] = literalMaskedJPEG(bits, opt)
    %literalMaskedJPEG - Independent mask fixture around the SOF3 generator
    arguments
        bits = 12
        opt.Bands = 1
        opt.Omit = [1 4]
        opt.Pad = 2
        opt.Code = 23
        opt.BMR = true
        opt.TMR = true
        opt.Justification = 'R'
        opt.Abpp = bits
        opt.Gap = 0
        opt.Tight = true
    end
    cfg = {'Bands', opt.Bands, 'Justification', opt.Justification, ...
        'Abpp', opt.Abpp, 'IC', 'M5', 'Tight', opt.Tight, 'RestartRows', 2};
    [~, pixels] = literalJPEG(bits, cfg{:});
    pads = false(7, 11);
    fill = opt.Code;
    if isempty(fill), fill = 0; end
    for k = 1:4
        y = floor((k - 1) / 2) * 4 + 1;
        x = mod(k - 1, 2) * 6 + 1;
        if ismember(k, opt.Omit)
            r = y:min(y+3, 7); c = x:min(x+5, 11);
            pads(r, c) = true;
            pixels(r, c, :) = fill;
        elseif ismember(k, opt.Pad)
            pads(y, x) = true;
            pixels(y, x, :) = fill;
            if opt.Bands == 3, pixels(y + 1, x, 1) = fill; end
        end
    end
    [~, ~, ~, blocks] = literalJPEG(bits, cfg{:}, Pixels=pixels);
    stored = setdiff(1:4, opt.Omit);
    if ~isempty(stored) && stored(1) ~= 1
        % Move APP6 to the first stored SOI.
        first = blocks{stored(1)};
        blocks{stored(1)} = [first(1:2) blocks{1}(3:29) first(3:end)];
    end
    code = [];
    if ~isempty(opt.Code)
        code = opt.Code;
        if opt.Justification == 'L'
            code = code * 2 ^ (8 * ceil(bits / 8) - bits);
        end
        code = bigEndian(code, ceil(bits / 8));
    end
    bmr = 4 * opt.BMR; tmr = 4 * opt.TMR;
    first = 10 + numel(code) + 4 * (bmr + tmr) + opt.Gap;
    prefix = [bigEndian(first, 4) 0 bmr 0 tmr 0 bits * ~isempty(code) code];
    offsets = repmat(2^32 - 1, 1, 4);
    if ~isempty(stored)
        lengths = cellfun(@numel, blocks(stored));
        offsets(stored) = [0 cumsum(lengths(1:end-1))];
    end
    if opt.BMR, prefix = [prefix bigEndian(offsets, 4)]; end
    if opt.TMR
        values = repmat(2^32 - 1, 1, 4);
        values(opt.Pad) = offsets(opt.Pad);
        prefix = [prefix bigEndian(values, 4)];
    end
    stream = [uint8(prefix) zeros(1, opt.Gap, 'uint8') blocks{stored}];
    bytes = literalJPEG(bits, cfg{:}, Payload=stream);
end

function raw = bigEndian(values, width)
    bytes = mod(floor(values ./ (256 .^ (width-1:-1:0)).'), 256);
    raw = reshape(bytes, 1, []);
end
