function [bytes, pixels, payload, blocks] = literalJPEG(bits, options)
    %literalJPEG - Independent predictive JPEG fixture with no NFX calls
    % Emit a simple fixed five-bit canonical code for categories 0..16.
    arguments
        bits = 12
        options.Size = [7 11]
        options.Block = [4 6]
        options.Bands = 1
        options.Predictor = 4
        options.Point = 0
        options.RestartRows = 0
        options.Tight = false
        options.AppEveryBlock = false
        options.Abpp = bits
        options.Justification = 'R'
        options.Pixels = []
        options.Payload = []
        options.IC = 'C5'
        options.Comrat = '00.0'
    end
    rows = options.Size(1); columns = options.Size(2);
    height = options.Block(1); width = options.Block(2);
    if ~height, height = rows; end
    if ~width, width = columns; end
    across = ceil(columns / width); down = ceil(rows / height);
    bands = options.Bands;
    type = 'uint8'; if bits > 8, type = 'uint16'; end
    p = options.Point;
    shift = p;
    if options.Justification == 'L', shift = max(p, bits - options.Abpp); end
    values = mod((0:rows * columns * bands - 1) .^ 2 * 751 + ...
        (0:rows * columns * bands - 1) * 31, 2 ^ min(bits, options.Abpp + shift));
    pixels = reshape(cast(floor(values / 2 ^ shift) * 2 ^ shift, type), ...
        rows, columns, bands);
    if ~isempty(options.Pixels), pixels = options.Pixels; end
    mode = 'B'; representation = 'MONO    '; labels = 'M';
    if bands == 3, mode = 'P'; representation = 'RGB     '; labels = 'RGB'; end
    color = double(bands == 3);
    app = uint8([255 230 0 25 double('NITF') 0 2 0 double(mode) ...
        be(across) be(down) color bits 0 14 0 color bits 1 1 0 0]);
    blocks = cell(1, 0);
    if isempty(options.Payload)
        for y = 1:height:rows
            for x = 1:width:columns
                if options.Tight
                    block = pixels(y:min(y+height-1, rows), x:min(x+width-1, columns), :);
                else
                    block = zeros(height, width, bands, type);
                    r = 1:min(height, rows - y + 1); c = 1:min(width, columns - x + 1);
                    block(r, c, :) = pixels(y + r - 1, x + c - 1, :);
                end
                extra = uint8([]);
                if isempty(blocks) || options.AppEveryBlock, extra = app; end
                blocks{end+1} = [uint8([255 216]) extra ...
                    encode(double(block) / 2 ^ p, bits, options) uint8([255 217])]; %#ok<AGROW>
            end
        end
        payload = [blocks{:}];
    else
        payload = options.Payload;
    end
    blank = repmat(' ', 1, 166);
    bandFields = '';
    for b = 1:bands, bandFields = [bandFields labels(b) '       N   0']; end %#ok<AGROW>
    image = ['IMIMAGE     20260917000000' repmat(' ', 1, 97) ...
        'U' blank '0' repmat(' ', 1, 42) ...
        sprintf('%08d%08dINT', rows, columns) representation 'VIS     ' ...
        sprintf('%02d%s 0%s%s%d', options.Abpp, options.Justification, ...
            options.IC, options.Comrat, bands) bandFields '0' mode ...
        sprintf('%04d%04d%04d%04d%02d', across, down, ...
            options.Block(2), options.Block(1), bits) ...
        '00100000000000001.0 0000000000'];
    n = numel(image); m = numel(payload);
    file = ['NITF02.1003BF01ORIGIN    20260917000000' ...
        repmat(' ', 1, 80) 'U' blank '00000000000' char([1 2 3]) ...
        repmat(' ', 1, 42) sprintf('%012d000404001%06d%010d', 404+n+m, n, m) ...
        '0000000000000000000000000'];
    assert(numel(file) == 404 && numel(image) == 443 + 13*(bands-1));
    bytes = [uint8(file) uint8(image) payload];
end

function data = encode(x, bits, opt)
    [rows, columns, bands] = size(x);
    p = opt.Point; pred = opt.Predictor; restart = opt.RestartRows;
    sof = [bits be(rows) be(columns) bands];
    sos = bands;
    for b = 1:bands
        sof = [sof b 17 0]; %#ok<AGROW>
        sos = [sos b 32]; %#ok<AGROW>
    end
    sof = [255 195 be(numel(sof) + 2) sof];
    dht = [255 196 0 36 2 zeros(1, 4) 17 zeros(1, 11) 0:16];
    dri = [];
    if restart, dri = [255 221 0 4 be(columns * restart)]; else, restart = rows; end
    sos = [255 218 be(6 + 2 * bands) sos pred 0 p];
    data = uint8([sof dht dri sos]);
    for start = 1:restart:rows
        if start > 1
            data = [data uint8([255 208 + mod((start-1)/restart - 1, 8)])]; %#ok<AGROW>
        end
        codes = cell(1, (min(start+restart-1,rows) - start + 1) * columns * bands);
        k = 1;
        for r = start:min(start + restart - 1, rows)
            for c = 1:columns
                for b = 1:bands
                    if r == start && c == 1
                        estimate = 2 ^ (bits - p - 1);
                    elseif r == start
                        estimate = x(r, c - 1, b);
                    elseif c == 1
                        estimate = x(r - 1, c, b);
                    else
                        a = x(r,c-1,b); v = x(r-1,c,b); d = x(r-1,c-1,b);
                        choices = [a v d a+v-d a+floor((v-d)/2) ...
                            v+floor((a-d)/2) floor((a+v)/2)];
                        estimate = choices(pred);
                    end
                    delta = mod(x(r,c,b) - estimate + 32768, 65536) - 32768;
                    category = ceil(log2(1 + abs(delta)));
                    code = dec2bin(category, 5);
                    if category > 0 && category < 16
                        if delta < 0, delta = delta + 2 ^ category - 1; end
                        code = [code dec2bin(delta, category)]; %#ok<AGROW>
                    end
                    codes{k} = code; k = k + 1;
                end
            end
        end
        stream = [codes{:}];
        stream(end+1:end+mod(-numel(stream),8)) = '1';
        raw = uint8(bin2dec(reshape(stream, 8, []).'));
        escaped = zeros(1, numel(raw) + nnz(raw == 255), 'uint8');
        escaped((1:numel(raw)) + [0 cumsum(raw(1:end-1) == 255).']) = raw;
        data = [data escaped]; %#ok<AGROW>
    end
end

function value = be(n)
    value = [floor(n / 256) mod(n, 256)];
end
