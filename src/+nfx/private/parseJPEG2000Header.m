function info = parseJPEG2000Header(data)
    %parseJPEG2000Header - Read through the last marker before SOT
    n = numel(data);
    check(n >= 4 && isequal(data(1:2),uint8([255 79])),'Missing raw codestream SOC.');
    info.main = repmat(struct('marker',0,'first',0,'last',0),1,0);
    info.tlm = zeros(0,2); info.tlm_style = zeros(1,0);
    info.dimensions = []; info.precision = []; info.rsiz = [];
    info.cod = []; info.qcd = [];
    p = 3; ntlm = 0;
    while p <= n-1 && be(data,p,2) ~= hex2dec('FF90')
        [marker,body,last] = jpeg2000Segment(data,p,n);
        info.main(end+1) = struct('marker',marker,'first',p,'last',last);
        switch marker
            case hex2dec('FF51')
                check(p == 3 && isempty(info.dimensions) && numel(body) >= 39,'Invalid SIZ placement or size.');
                bands = be(body,35,2);
                check(bands >= 1 && bands <= 16384 && numel(body) == 36+3*bands,'Invalid SIZ components.');
                info.rsiz = be(body,1,2);
                info.dimensions = [be(body,7,4) be(body,3,4) bands];
                info.tile_size = [be(body,23,4) be(body,19,4)];
                info.offsets = [be(body,11,4) be(body,15,4) be(body,27,4) be(body,31,4)];
                components = reshape(double(body(37:end)),3,[]);
                check(all(components(1,:) == components(1,1)) && all(components(2:3,:) == 1,'all'), ...
                    'Expected equally sampled components with uniform unsigned precision.');
                info.precision = components(1,1)+1;
            case hex2dec('FF52')
                check(isempty(info.cod) && numel(body) == 10,'Unsupported or repeated COD.');
                info.cod = double(body);
            case hex2dec('FF5C')
                check(isempty(info.qcd),'Repeated QCD.');
                info.qcd = double(body);
            case hex2dec('FF55')
                check(numel(body) >= 2 && double(body(1)) == ntlm,'Invalid TLM sequence.');
                style = double(body(2)); st = bitand(bitshift(style,-4),3); sp = bitand(bitshift(style,-6),1);
                check(any(st == [0 1 2]) && sp == 1 && bitand(style,143) == 0,'Unsupported TLM style.');
                width = st+4;
                check(mod(numel(body)-2,width) == 0,'Truncated TLM entries.');
                entries = zeros((numel(body)-2)/width,2);
                for k = 1:size(entries,1)
                    at = 3+(k-1)*width;
                    if st == 0, entries(k,1) = size(info.tlm,1)+k-1;
                    else, entries(k,1) = be(body,at,st); end
                    entries(k,2) = be(body,at+st,4);
                end
                info.tlm = [info.tlm;entries];
                info.tlm_style(end+1) = style; ntlm = ntlm+1;
            case hex2dec('FF64')
                check(numel(body) >= 2,'Truncated COM.');
            otherwise
                error('nfx:JPEG2000Structure','Unsupported main-header marker 0x%04X.',marker);
        end
        p = last+1;
    end
    check(~isempty(info.dimensions) && ~isempty(info.cod) && ~isempty(info.qcd),'Missing SIZ, COD or QCD.');
    check(all(info.dimensions > 0) && all(info.tile_size > 0),'Invalid image or tile dimensions.');
    info.main_end = p-1;
end

function value = be(data,first,count)
    value = double(data(first:first+count-1))*256.^(count-1:-1:0).';
end

function check(ok,message)
    if ~ok, error('nfx:JPEG2000Structure','%s',message); end
end
