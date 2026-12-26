function data = normalizeJPEG2000(data,profile)
    %normalizeJPEG2000 - Reorder complete parts and rebuild profile TLMs
    info = parseJPEG2000(data);
    epje = strcmp(profile,'EPJE');
    % The CLI writes Rsiz=0. Check the actual bounded Profile-1 settings
    % before changing the declaration; no coding parameters are changed.
    if ~any(info.rsiz == [0 2])
        error('nfx:JPEG2000Profile','Unexpected encoder capability declaration.');
    end
    parts = info.parts;
    [~,order] = sortrows([[parts.index].' [parts.tile].'],[1 2]);
    parts = parts(order);
    lengths = [parts.last] - [parts.first] + 1;
    main = jpeg2000Main(data, info, epje, [parts.tile], lengths);
    main(7:8) = uint8([0 2]);
    output = zeros(1, numel(main) + sum(lengths) + 2, 'uint8');
    output(1:numel(main)) = main;
    at = numel(main) + 1;
    for k = 1:numel(parts)
        bytes = data(parts(k).first:parts(k).last);
        output(at:at+numel(bytes)-1) = bytes; at = at+numel(bytes);
    end
    output(end-1:end) = uint8([255 217]);
    inspectJPEG2000(output,profile);
    data = output;
end
