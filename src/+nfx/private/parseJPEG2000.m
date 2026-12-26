function info = parseJPEG2000(data)
    %parseJPEG2000 - Walk marker lengths and SOT boundaries, never scan entropy
    n = numel(data);
    info = parseJPEG2000Header(data);
    p = info.main_end + 1;
    part = struct('first',0,'last',0,'tile',0,'index',0,'count',0, ...
        'data_first',0,'packet_lengths',zeros(1,0),'plt_count',0);
    info.parts = repmat(part,1,0);
    while p <= n-1 && be(data,p,2) == hex2dec('FF90')
        check(p+11 <= n && be(data,p+2,2) == 10,'Invalid SOT.');
        part.first = p; part.last = p+be(data,p+6,4)-1;
        check(part.last >= p+13 && part.last <= n-2,'Invalid tile-part length.');
        part.tile = be(data,p+4,2); part.index = double(data(p+10)); part.count = double(data(p+11));
        at = p+12; lengths = zeros(1,0,'uint8'); part.plt_count = 0;
        while at <= part.last-1 && be(data,at,2) ~= hex2dec('FF93')
            [marker,body,last] = jpeg2000Segment(data,at,part.last);
            if marker == hex2dec('FF58')
                check(~isempty(body) && double(body(1)) == part.plt_count,'Invalid PLT sequence.');
                lengths = [lengths body(2:end)]; %#ok<AGROW>
                part.plt_count = part.plt_count+1;
            elseif marker == hex2dec('FF64')
                check(numel(body) >= 2,'Truncated tile COM.');
            else
                error('nfx:JPEG2000Structure','Unsupported tile-header marker 0x%04X.',marker);
            end
            at = last+1;
        end
        check(at <= part.last-1 && be(data,at,2) == hex2dec('FF93'),'Missing SOD.');
        part.data_first = at+2;
        part.packet_lengths = packetLengths(lengths);
        check(part.plt_count > 0 && sum(part.packet_lengths) == part.last-at-1,'PLT does not cover the tile-part data.');
        info.parts(end+1) = part;
        p = part.last+1;
    end
    check(p == n-1 && be(data,p,2) == hex2dec('FFD9'),'Missing EOC or trailing codestream data.');
    check(~isempty(info.parts),'No tile-parts.');
    actual = [[info.parts.tile].' ([info.parts.last]-[info.parts.first]+1).'];
    check(isequal(info.tlm,actual),'TLM entries disagree with physical tile-parts.');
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
