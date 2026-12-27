function report = importWarning(report, field, message) %#codegen
    %importWarning - Flag a preserved field outside the normal writing rules
    report.complete = false;
    report.issues(end + 1) = struct('severity', 'warning', ...
        'id', 'ImportedField', 'field', field, ...
        'message', message, 'reference', report.scope);
end
