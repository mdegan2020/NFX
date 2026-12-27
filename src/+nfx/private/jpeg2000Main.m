function main = jpeg2000Main(data, info, epje, tiles, lengths)
    %jpeg2000Main - Replace the TLM directory for a physical tile order
    if isempty(info)
        main = data; % Already stripped of TLM markers during indexing.
    else
        main = data(1:info.main_end);
        keep = true(size(main));
        for k = 1:numel(info.main)
            m = info.main(k);
            if m.marker == hex2dec('FF55'), keep(m.first:m.last) = false; end
        end
        main = main(keep);
    end
    width = 4 + 2 * epje; capacity = floor((65535 - 4) / width);
    for first = 1:capacity:numel(tiles)
        count = min(capacity, numel(tiles) - first + 1);
        z = (first - 1) / capacity;
        if z > 255, error('nfx:JPEG2000Profile', 'Too many TLM segments.'); end
        header = [uint8([255 85]) bigEndian(4 + count * width, 2).' uint8([z 64 + 32 * epje])];
        entries = zeros(width, count, 'uint8');
        idx = first:first + count - 1;
        if epje, entries(1:2, :) = bigEndian(tiles(idx), 2); end
        entries(end-3:end, :) = bigEndian(lengths(idx), 4);
        main = [main header reshape(entries, 1, [])]; %#ok<AGROW>
    end
end

function bytes = bigEndian(values, width)
    bytes = uint8(mod(floor(reshape(values, 1, []) ./ 256 .^ (width-1:-1:0).'), 256));
end
