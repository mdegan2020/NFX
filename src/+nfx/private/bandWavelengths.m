function [flags, nm, outside] = bandWavelengths(data) %#codegen
    %bandWavelengths - Extract band centers from a validated BANDSB snapshot.
    mask = uint32(0);
    for k = 119:122, mask = bitshift(mask, 8) + uint32(data(k)); end
    flags = bitget(mask, 1:32) ~= 0;
    nm = zeros(1, 0);
    outside = false;
    if ~flags(25) && ~flags(22), return; end

    count = str2double(char(data(1:5)));
    nm = zeros(1, count);
    at = 123 + 28 * flags(32) + 7 * flags(31) + 32 * flags(30);
    unit = char(data(at));
    widths = double(flags) .* bandFieldWidths();
    stride = sum(widths);
    % The two representations are mutually exclusive. In either case
    % the center precedes the remaining spectral fields.
    at = at + 1 + sum(widths(26:29));
    for k = 1:count
        center = str2double(char(data(at:at + 6)));
        if flags(20) && flags(22)
            bound = at + sum(widths(21:25));
            lower = str2double(char(data(bound:bound + 6)));
            upper = str2double(char(data(bound + 7:bound + 13)));
            outside = outside || center < lower || center > upper;
        end
        if unit == 'U'
            nm(k) = center * 1000;
        else
            nm(k) = 1e7 / center;
        end
        at = at + stride;
    end
end
