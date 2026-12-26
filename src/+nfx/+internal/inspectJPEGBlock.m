function [scan, last] = inspectJPEGBlock(data, first, info, index, requireApp, appOnly)
    %inspectJPEGBlock - Bound one SOI..EOI frame before calling either decoder
    % NITF APP6 is required immediately after the first stored SOI. Read
    % length-delimited marker segments before looking for entropy markers.
    available(first + 1 <= numel(data));
    check(data(first) == 255 && ...
        data(first + 1) == 216, 'Missing lossless JPEG SOI.');
    pos = first + 2;
    ids = [];
    tables = cell(1, 4);
    scan = struct('rows', 0, 'columns', 0, 'restart', 0, 'predictor', 0, ...
        'point', 0, 'dc', {{}}, 'intervals', zeros(2, 0));
    app = false;
    while true
        available(pos < numel(data));
        check(data(pos) == 255, 'Missing JPEG marker.');
        while pos < numel(data) && data(pos + 1) == 255, pos = pos + 1; end
        available(pos + 3 <= numel(data));
        marker = data(pos + 1);
        if requireApp && ~app
            check(pos == first + 2 && marker == 230, ...
                'The first JPEG block must begin with SOI and NITF APP6.');
        end
        len = word(data, pos + 2);
        check(len >= 2, 'Invalid JPEG marker length.');
        available(pos + 1 + len <= numel(data));
        raw = double(data(pos + 4:pos + 1 + len));
        pos = pos + 2 + len;
        switch marker
            case 230 % APP6, MIL-STD-188-198A Notice 3, Table XV
                if numel(raw) < 5 || ~isequal(raw(1:5), [78 73 84 70 0])
                    error('nfx:JPEGUnsupported', 'Unsupported NITF APP6 extension.');
                end
                check(~app && numel(raw) == 23, 'Invalid or repeated NITF APP6.');
                color = double(info.bands == 3);
                check(isequal(raw(6:7), [2 0]) && raw(8) == double(info.mode) && ...
                    word(raw, 9) == info.across && word(raw, 11) == info.down && ...
                    raw(13) == color && any(raw(14) == [info.abpp info.precision]) && ...
                    raw(15) <= 99 && raw(16) == 14 && raw(17) == 0 && ...
                    raw(18) == color && raw(19) == info.precision && ...
                    isequal(raw(20:23), [1 1 0 0]), ...
                    'Lossless JPEG APP6 disagrees with the image layout or process.');
                app = true;
                if nargin > 5 && appOnly
                    last = pos - 1;
                    return
                end
            case 195 % SOF3
                check(isempty(ids) && numel(raw) == 6 + 3 * info.bands && ...
                    raw(1) == info.precision && raw(6) == info.bands, ...
                    'Invalid lossless JPEG frame precision or component count.');
                ids = raw(7:3:end);
                check(numel(unique(ids)) == info.bands && all(raw(8:3:end) == 17) && ...
                    all(raw(9:3:end) == 0), 'Expected distinct, unsampled SOF3 components.');
                scan.rows = word(raw, 2); scan.columns = word(raw, 4);
                r = floor((index - 1) / info.across) * info.height;
                c = mod(index - 1, info.across) * info.width;
                check(any(scan.rows == [info.height info.rows - r]) && ...
                    any(scan.columns == [info.width info.columns - c]) && ...
                    scan.rows <= info.height && scan.columns <= info.width, ...
                    'Lossless JPEG frame size disagrees with its block.');
            case 196 % DHT
                tables = huffman(raw, tables);
            case 221 % DRI
                check(numel(raw) == 2, 'Invalid JPEG restart interval.');
                scan.restart = word(raw, 1);
            case 218 % SOS
                check(~isempty(ids) && numel(raw) == 4 + 2 * info.bands && ...
                    raw(1) == info.bands && isequal(raw(2:2:end-3), ids), ...
                    'A single interleaved scan must match the SOF3 components.');
                select = raw(3:2:end-3) / 16;
                check(all(select == fix(select) & select <= 3) && ...
                    ~any(cellfun(@isempty, tables(select + 1))), ...
                    'A lossless JPEG scan requires embedded DC Huffman tables.');
                scan.dc = tables(select + 1);
                scan.predictor = raw(end - 2); scan.point = raw(end);
                check(scan.predictor >= 1 && scan.predictor <= 7 && ...
                    raw(end - 1) == 0 && scan.point < info.precision && ...
                    mod(scan.restart, scan.columns) == 0, ...
                    'Invalid predictor, point transform or restart interval.');
                [scan.intervals, last] = entropy(data, pos, scan, info.bands);
                return
            case {231, 254} % APP7 directory and COM do not affect sample values.
            otherwise
                error('nfx:JPEGUnsupported', ...
                    'Unsupported marker FF%02X in a predictive JPEG block.', marker);
        end
    end
end

function value = word(data, pos)
    value = double(data(pos)) * 256 + double(data(pos + 1));
end

function tables = huffman(raw, tables)
    pos = 1;
    check(~isempty(raw), 'Empty JPEG Huffman marker.');
    while pos <= numel(raw)
        check(pos + 16 <= numel(raw) && raw(pos) <= 3, 'Invalid JPEG DC table selector.');
        id = raw(pos) + 1;
        counts = raw(pos + (1:16));
        n = sum(counts); pos = pos + 17;
        check(n >= 1 && n <= 17 && pos + n - 1 <= numel(raw) && ...
            sum(counts .* 2 .^ (16 - (1:16))) < 65536, ...
            'Invalid or oversubscribed lossless JPEG Huffman table.');
        symbols = raw(pos:pos + n - 1);
        check(all(symbols <= 16) && numel(unique(symbols)) == n, ...
            'Invalid JPEG lossless difference categories.');
        tables{id} = struct('counts', counts, 'symbols', symbols);
        pos = pos + n;
    end
end

function [ranges, last] = entropy(data, first, scan, bands)
    % Only FF00 represents an entropy byte. Skip marker fill bytes and check
    % every restart, including the count and lower bound on coded bits.
    count = scan.rows * scan.columns;
    step = scan.restart;
    if step == 0, step = count; end
    n = ceil(count / step);
    available(count * bands <= 8 * (numel(data) - first + 1));
    ranges = zeros(2, n);
    start = first; pos = first; k = 1;
    chunk = min(65536, max(256, 2 * count * bands));
    while pos < numel(data)
        stop = min(numel(data) - 1, pos + chunk - 1);
        ff = find(data(pos:stop) == 255) + pos - 1;
        stops = ff(data(ff + 1) ~= 0);
        for at = stops
            if at < start, continue; end
            tail = at + 1;
            while tail <= numel(data) && data(tail) == 255, tail = tail + 1; end
            available(tail <= numel(data));
            need = min(step, count - (k - 1) * step);
            check((at - start) * 8 >= need * bands, 'Short JPEG restart interval.');
            ranges(:, k) = [start; at - 1];
            if k == n
                check(data(tail) == 217, 'Expected lossless JPEG EOI.');
                last = tail;
                return
            end
            check(data(tail) == 208 + mod(k - 1, 8), 'Incorrect JPEG restart sequence.');
            k = k + 1; start = tail + 1;
        end
        pos = max(stop + 1, start);
    end
    available(false);
end

function available(ok)
    if ~ok, error('nfx:JPEGTruncated', 'Truncated lossless JPEG block.'); end
end

function check(ok, message)
    if ~ok, error('nfx:JPEGFormat', '%s', message); end
end
