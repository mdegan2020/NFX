function value = hasUnknownTRE(report) %#codegen
    %hasUnknownTRE - Only opaque tags can conceal a missing model companion.
    % Local validation warnings for known payloads leave other rules active.
    value = any(strcmp({report.issues.id}, 'UnknownTRE'));
end
