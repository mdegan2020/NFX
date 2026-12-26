function widths = bandFieldWidths() %#codegen
    %bandFieldWidths - Per-band bytes indexed by mask bit plus one.
    % Cube fields and auxiliary groups lie outside the repeating band.
    widths = [zeros(1, 6) 48 32 24 16 14 16 10 14 16 11 6 16 ...
        8 14 7 7 7 7 7 5 3 1 50 0 0 0];
end
