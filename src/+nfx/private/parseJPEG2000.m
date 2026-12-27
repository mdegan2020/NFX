function info = parseJPEG2000(data)
    %parseJPEG2000 - Walk marker lengths and SOT boundaries, never scan entropy
    n = numel(data);
    info = parseJPEG2000Header(data);
    p = info.main_end + 1;
    part = struct('first',0,'last',0,'tile',0,'index',0,'count',0, ...
        'data_first',0,'packet_lengths',zeros(1,0),'plt_count',0);
    info.parts = repmat(part,1,0);
    get = @(offset, count) data(offset + 1:offset + count);
    while p <= n-1 && be(data,p,2) == hex2dec('FF90')
        part = parseJPEG2000Part(get, p, n - 2);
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

function check(ok,message)
    if ~ok, error('nfx:JPEG2000Structure','%s',message); end
end
