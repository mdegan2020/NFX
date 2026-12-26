function [marker,body,last] = jpeg2000Segment(data,first,limit)
    %jpeg2000Segment - Check and extract a length-delimited marker body
    check(first+3 <= limit,'Truncated marker segment.');
    marker = be(data,first,2); count = be(data,first+2,2);
    last = first+1+count;
    check(count >= 2 && last <= limit,'Invalid marker length.');
    body = data(first+4:last);
end

function value = be(data,first,count)
    value = double(data(first:first+count-1))*256.^(count-1:-1:0).';
end

function check(ok,message)
    if ~ok, error('nfx:JPEG2000Structure','%s',message); end
end
