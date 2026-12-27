function report = securityFileReport(records, images, texts, header) %#codegen
    %securityFileReport - Check copied dates and the file-header prerequisite
    report = securityDocumentReport(records, header.fdt, ...
        header.fsclsy, header.fsctlh);
    anySegment = false;
    for k = 1:numel(images)
        image = images(k).header;
        child = securityDocumentReport(images(k).tre_records, header.fdt, ...
            image.isclsy, image.isctlh);
        anySegment = anySegment || ~child.complete;
        report = mergeReport(report, child, sprintf('images(%d).', k));
    end
    for k = 1:numel(texts)
        text = texts(k).header;
        child = securityDocumentReport(texts(k).tre_records, header.fdt, ...
            text.tsclsy, text.tsctlh);
        anySegment = anySegment || ~child.complete;
        report = mergeReport(report, child, sprintf('texts(%d).', k));
    end
    coverage = unknownTREReport(records);
    report = addIssue(report, anySegment && ~hasUnknownTRE(coverage) && ...
        ~any(strcmp({records.tag}, 'SECURA')), 'MissingFileSecurity', ...
        'tre_records', 'A segment SECURA requires a file-header SECURA.', ...
        'STDI-0002-1 Appendix AI');
end
