function output = decodeJPEGBlock(data, scan, precision)
    %decodeJPEGBlock - Predictive lossless Huffman decoder (ITU-T T.81 Annex H)
    % Use integer-valued doubles for the bit reservoir and prediction. This
    % avoids saturating arithmetic on differences and intermediate sums.
    bands = numel(scan.dc);
    columns = scan.columns;
    type = 'uint8';
    if precision > 8, type = 'uint16'; end
    output = zeros(scan.rows, columns, bands, type);
    [sizes, cats, bits] = lookup(scan.dc);
    initial = 2 ^ (precision - scan.point - 1);
    scale = 2 ^ scan.point;
    powers = 2 .^ (0:31);
    height = scan.restart / columns;
    if height == 0, height = scan.rows; end
    previous = zeros(bands, columns);
    current = previous;
    for part = 1:size(scan.intervals, 2)
        raw = data(scan.intervals(1, part):scan.intervals(2, part));
        raw(find(raw == 255) + 1) = [];
        available = 8 * numel(raw);
        % Four bytes cover a 16-bit code and 15 magnitude bits of lookahead.
        raw = [raw uint8([255 255 255 255])]; %#ok<AGROW>
        reservoir = 0; n = 0; at = 1;
        start = (part - 1) * height + 1;
        for row = start:min(start + height - 1, scan.rows)
            for col = 1:columns
                for b = 1:bands
                    while n < bits
                        reservoir = reservoir * 256 + double(raw(at));
                        n = n + 8; at = at + 1;
                    end
                    key = floor(reservoir / powers(n - bits + 1)) + 1;
                    len = sizes(key, b);
                    category = cats(key, b);
                    if len == 0, error('nfx:JPEGFormat', 'Undefined JPEG Huffman code.'); end
                    n = n - len;
                    reservoir = reservoir - floor(reservoir / powers(n + 1)) * powers(n + 1);
                    if category == 0
                        delta = 0;
                    elseif category == 16
                        delta = 32768;
                    else
                        while n < category
                            reservoir = reservoir * 256 + double(raw(at));
                            n = n + 8; at = at + 1;
                        end
                        n = n - category;
                        delta = floor(reservoir / powers(n + 1));
                        reservoir = reservoir - delta * powers(n + 1);
                        if delta < powers(category)
                            delta = delta + 1 - powers(category + 1);
                        end
                    end
                    if 8 * (at - 1) - n > available
                        error('nfx:JPEGFormat', 'Truncated lossless JPEG differences.');
                    end
                    if row == start
                        if col == 1, estimate = initial;
                        else, estimate = current(b, col - 1);
                        end
                    elseif col == 1
                        estimate = previous(b, col);
                    else
                        a = current(b, col - 1);
                        above = previous(b, col);
                        corner = previous(b, col - 1);
                        switch scan.predictor
                            case 1, estimate = a;
                            case 2, estimate = above;
                            case 3, estimate = corner;
                            case 4, estimate = a + above - corner;
                            case 5, estimate = a + floor((above - corner) / 2);
                            case 6, estimate = above + floor((a - corner) / 2);
                            otherwise, estimate = floor((a + above) / 2);
                        end
                    end
                    value = mod(estimate + delta, 65536);
                    if value >= 2 * initial
                        error('nfx:JPEGFormat', 'JPEG sample exceeds the frame precision.');
                    end
                    current(b, col) = value;
                end
            end
            output(row, :, :) = reshape(current.' * scale, 1, columns, bands);
            previous = current;
        end
        left = available - (8 * (at - 1) - n);
        if left > 7 || (left > 0 && mod(double(raw(end - 4)), 2 ^ left) ~= 2 ^ left - 1)
            error('nfx:JPEGFormat', 'Unexpected bytes or fill bits after JPEG scan data.');
        end
    end
end

function [sizes, cats, bits] = lookup(tables)
    % A prefix table has at most 2^16 entries per component.
    bits = 0;
    for k = 1:numel(tables)
        bits = max(bits, find(tables{k}.counts, 1, 'last'));
    end
    sizes = zeros(2 ^ bits, numel(tables)); cats = sizes;
    for k = 1:numel(tables)
        t = tables{k}; pos = 1; first = 1;
        for len = 1:bits
            width = 2 ^ (bits - len);
            for j = 1:t.counts(len)
                last = first + width - 1;
                sizes(first:last, k) = len;
                cats(first:last, k) = t.symbols(pos);
                pos = pos + 1; first = last + 1;
            end
        end
    end
end
