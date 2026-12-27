function info = inspectJPEG2000(data,profile)
    %inspectJPEG2000 - Validate the bounded BPJ2K01.20 lossless configuration
    info = checkJPEG2000Header(parseJPEG2000(data), profile);
    for k = 1:numel(info.parts)
        checkJPEG2000Part(info.parts(k), k, info);
    end
end
