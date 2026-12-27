function checkJPEG2000Part(part, k, info)
    %checkJPEG2000Part - Enforce one physical part's profile and TLM entry
    epje = strcmp(info.profile, 'EPJE');
    check(part.last - part.first + 1 == info.tlm(k, 2), ...
        'TLM entry disagrees with physical tile-part length.');
    check(part.tile == info.tlm(k, 1) && part.index == floor((k - 1) / info.tile_count) && ...
        part.count == 1 + 5 * epje, 'Incorrect physical tile-part ordering.');
    check(~epje || part.plt_count == 1, 'EPJE requires one PLT per tile-part.');
    check(numel(part.packet_lengths) == 20 * info.dimensions(3) * (6 - 5 * epje), ...
        'Packet count disagrees with layers, resolutions and components.');
end

function check(ok, message)
    if ~ok, error('nfx:JPEG2000Profile', '%s', message); end
end
