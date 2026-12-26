function info = inspectJPEG2000(data,profile)
    %inspectJPEG2000 - Validate the bounded BPJ2K01.20 lossless configuration
    info = checkJPEG2000Header(parseJPEG2000(data), profile);
    epje = strcmp(info.profile, 'EPJE');
    tileCount = info.tile_count;
    partsPerTile = 1+5*epje;
    check(numel(info.parts) == tileCount*partsPerTile,'Wrong number of tile-parts.');
    expectedTiles = repmat(0:tileCount-1,1,partsPerTile);
    expectedParts = repelem(0:partsPerTile-1,tileCount);
    check(isequal([info.parts.tile],expectedTiles) && isequal([info.parts.index],expectedParts) && ...
        all([info.parts.count] == partsPerTile),'Incorrect physical tile-part ordering.');
    if epje, check(all([info.parts.plt_count] == 1),'EPJE requires one PLT per tile-part.'); end
    packetCount = arrayfun(@(part) numel(part.packet_lengths),info.parts);
    check(all(packetCount == 20*info.dimensions(3)*(6-5*epje)), ...
        'Packet count disagrees with layers, resolutions and components.');
end

function check(ok,message)
    if ~ok, error('nfx:JPEG2000Profile','%s',message); end
end
