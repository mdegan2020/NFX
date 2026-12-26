function value = readerDigest(data, offset, remaining)
    %readerDigest - Hash a file or little-endian native samples in array order
    digest = java.security.MessageDigest.getInstance('SHA-256');
    chunk = 2^20;
    if ischar(data) || isstring(data)
        fid = fopen(data, 'rb');
        assert(fid >= 0, 'oracle:Open', 'Cannot open %s.', data);
        close = onCleanup(@() fclose(fid));
        if nargin < 2
            assert(fseek(fid, 0, 'eof') == 0);
            offset = 0;
            remaining = ftell(fid);
        end
        assert(fseek(fid, offset, 'bof') == 0);
        while remaining > 0
            bytes = fread(fid, min(chunk, remaining), '*uint8');
            if isempty(bytes), break; end
            digest.update(typecast(bytes, 'int8'));
            remaining = remaining - numel(bytes);
        end
        assert(remaining == 0, 'oracle:Read', 'Short read.');
        [message, number] = ferror(fid);
        assert(number == 0, 'oracle:Read', '%s', message);
    else
        assert(isa(data, 'uint16') || isa(data, 'uint8'));
        [~, ~, endian] = computer;
        for first = 1:chunk:numel(data)
            part = data(first:min(end, first + chunk - 1));
            if endian == 'B', part = swapbytes(part); end
            digest.update(typecast(part(:), 'int8'));
        end
    end
    value = lower(reshape(dec2hex(typecast(digest.digest(), 'uint8'), 2).', 1, []));
end
