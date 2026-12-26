function report = contextImageReport(contexts, images, snip) %#codegen
    %contextImageReport - Validate model companions in every selected frame set
    if nargin < 3, snip = false; end
    report = newReport('Effective image metadata');
    for k = 1:numel(contexts)
        records = contexts(k).records; header = images(contexts(k).image).header;
        coverage = unknownTREReport(records);
        inherited = unknownTREReport(contexts(k).file_records);
        opaque = hasUnknownTRE(coverage);
        report = mergeReport(report, ...
            supportImageReport(records, images(contexts(k).image), opaque), '');
        report = mergeReport(report, storedValueReport(records, header), '');
        for j = find(strcmp({records.tag}, 'BANDSB'))
            child = bandImageReport(records(j).payload, header, snip);
            report = mergeReport(report, child, sprintf('images(%d).', contexts(k).image));
        end
        report = mergeReport(report, coverage, '');
        report = mergeReport(report, inherited, '');
        if opaque || hasUnknownTRE(inherited), continue; end
        prefix = sprintf('contexts(%.0f:%.0f).',contexts(k).first,contexts(k).last);
        report = mergeReport(report,rsmSetReport(records,header),[prefix 'rsm.']);
        report = mergeReport(report,glasImageReport(records,header),[prefix 'glas.']);
    end
end
