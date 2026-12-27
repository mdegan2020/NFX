function part = parseJPEG2000Part(get, first, limit)
    %parseJPEG2000Part - Inspect SOT through SOD, without reading entropy
    % GET uses zero-based offsets. Returned positions are one-based.
    check(first + 11 <= limit, 'Truncated SOT.');
    sot = get(first - 1, 12);
    check(isequal(sot(1:4), uint8([255 144 0 10])), 'Invalid SOT.');
    part.first = first;
    part.last = first + be(sot, 7, 4) - 1;
    check(part.last >= first + 13 && part.last <= limit, 'Invalid tile-part length.');
    part.tile = be(sot, 5, 2);
    part.index = double(sot(11));
    part.count = double(sot(12));
    at = first + 12; lengths = zeros(1, 0, 'uint8'); tables = 0;
    while true
        check(at <= part.last - 1, 'Missing SOD.');
        marker = be(get(at - 1, 2), 1, 2);
        if marker == hex2dec('FF93'), break; end
        check(at + 3 <= part.last, 'Truncated marker segment.');
        n = be(get(at + 1, 2), 1, 2);
        check(n >= 2 && at + n + 1 <= part.last, 'Invalid marker length.');
        if marker == hex2dec('FF58')
            body = get(at + 3, n - 2);
            check(~isempty(body) && double(body(1)) == tables, 'Invalid PLT sequence.');
            lengths = [lengths body(2:end)]; %#ok<AGROW>
            tables = tables + 1;
        elseif marker == hex2dec('FF64')
            check(n >= 4, 'Truncated tile COM.');
        else
            error('nfx:JPEG2000Structure', 'Unsupported tile-header marker 0x%04X.', marker);
        end
        at = at + 2 + n;
    end
    part.data_first = at + 2;
    part.packet_lengths = packetLengths(lengths);
    part.plt_count = tables;
    check(tables > 0 && sum(part.packet_lengths) == part.last - at - 1, ...
        'PLT does not cover the tile-part data.');
end

function value = be(data,first,count)
    value = double(data(first:first+count-1))*256.^(count-1:-1:0).';
end

function values = packetLengths(bytes)
    values = zeros(1,nnz(bytes < 128)); next = 1; value = 0; width = 0;
    for k = 1:numel(bytes)
        value = value*128+double(bitand(bytes(k),127)); width = width+1;
        check(width <= 5 && value <= 2^32-1,'Oversized PLT packet length.');
        if bytes(k) < 128
            check(value > 0,'Zero-length packet.');
            values(next) = value; next = next+1; value = 0; width = 0;
        end
    end
    check(width == 0,'Truncated PLT packet length.');
end

function check(ok,message)
    if ~ok, error('nfx:JPEG2000Structure','%s',message); end
end
