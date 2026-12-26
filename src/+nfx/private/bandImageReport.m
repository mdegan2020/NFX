function report = bandImageReport(data, header, snip) %#codegen
    %bandImageReport - Check each effective BANDSB against the image fields.
    reference = 'STDI-0002-1 Appendix X, Table X.9-1, rules 1 and 2';
    countID = 'BandCount';
    wavelengthID = 'BandWavelength';
    if snip
        % Keep the original identifiers for callers of profile validation.
        countID = 'SNIPBandCount';
        wavelengthID = 'SNIPBandWavelength';
    end
    report = newReport(reference);
    count = str2double(char(data(1:5)));
    report = addIssue(report, count ~= header.nbands + sum(header.xbands), ...
        countID, 'BANDSB.count', ...
        'BANDSB must describe every stored band.', reference);
    actual = header.isubcat;
    if ~report.valid || count ~= numel(actual), return; end
    [~, wavelength] = bandWavelengths(data);
    if isempty(wavelength), return; end
    for k = 1:count
        if ~isfinite(actual(k)) || wavelength(k) > 999999 || ...
                ~isequal(bandDecimal(wavelength(k), 6), bandDecimal(actual(k), 6))
            report = addIssue(report, true, wavelengthID, ...
                sprintf('header.isubcat(%d)', k), ...
                'ISUBCAT must match the BANDSB wavelength in nanometers.', reference);
            return
        end
    end
end
