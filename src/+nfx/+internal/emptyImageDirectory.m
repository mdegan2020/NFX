function value = emptyImageDirectory() %#codegen
    %emptyImageDirectory - Value-only addressing for deferred region reads
    % Offsets count bytes from the start of the NITF image payload.
    value = struct('ready', false, 'prefix', zeros(1, 0, 'uint8'), ...
        'offsets', zeros(1, 0), 'lengths', zeros(1, 0), ...
        'first', 0, 'fill', zeros(1, 0), 'hasPad', false(1, 0), 'cost', 0);
end
