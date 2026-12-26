function status = jpegFailure(status, exception)
    %jpegFailure - Normalize predictive JPEG parsing and decoding errors
    status.code = 'MalformedFile'; status.pixels_complete = false;
    if strcmp(exception.identifier, 'nfx:JPEGUnsupported')
        status.code = 'UnsupportedFeature';
    elseif contains(exception.identifier, 'nomem', IgnoreCase=true) || ...
            contains(exception.identifier, 'sizeLimit', IgnoreCase=true)
        status.code = 'ResourceLimit';
    end
    status.message = exception.message;
end
