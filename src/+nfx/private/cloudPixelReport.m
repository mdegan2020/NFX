function report = cloudPixelReport(records, image) %#codegen
    %cloudPixelReport - Check cloud samples without resolving model companions
    report = newReport('STDI-0002-1 Appendix AV');
    h = image.header;
    if ~strcmp(h.icat, 'CLOUD') && ~any(strcmp({records.tag}, 'CSCCGA'))
        return
    end
    pixels = zeros(0, 0, 'uint8');
    if image.pixelsLoaded, pixels = image.data; end
    report = addIssue(report, ~validCloudSamples(pixels, h.isubcat_text) || ...
        any(~isnan(h.isubcat)), 'CloudPixels', 'tre_records', ...
        'Use binary or percentage cloud values, with 253 fill and 254 unknown.', ...
        report.scope);
end
