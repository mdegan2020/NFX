function value = isLosslessJPEG(ic) %#codegen
    %isLosslessJPEG - Predictive JPEG storage uses a per-block SOF3 stream
    value = strcmp(ic, 'C5') || strcmp(ic, 'M5');
end
