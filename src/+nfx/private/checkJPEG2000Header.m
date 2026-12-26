function info = checkJPEG2000Header(info, profile)
    %checkJPEG2000Header - Validate the shared profile and TLM directory
    if strcmp(profile, 'auto')
        check(numel(info.cod) >= 2 && any(info.cod(2) == [0 1]), ...
            'Cannot identify the supported NPJE/EPJE progression.');
        profile = 'NPJE';
        if info.cod(2) == 1, profile = 'EPJE'; end
    end
    epje = strcmp(profile,'EPJE');
    check(info.rsiz == 2,'Expected JPEG 2000 Profile-1.');
    check(all(info.tile_size == 1024) && all(info.offsets == 0),'Expected aligned 1024-square tiles.');
    check(any(info.precision == [8 16]),'Expected unsigned native 8/16-bit precision.');
    check(isequal(info.cod,[0 double(epje) 0 20 0 5 4 4 0 1]), ...
        'Expected 20 layers, six resolutions, maximal precincts, 64-square blocks and reversible coding.');
    expectedQCD = [64 8*info.precision 8*repmat(info.precision+[1 1 2],1,5)];
    check(isequal(info.qcd,expectedQCD), ...
        'Expected two guard bits and unquantized reversible subbands.');
    tileCount = prod(ceil(info.dimensions(1:2)/1024));
    check(tileCount <= 65535,'Too many tiles.');
    partsPerTile = 1+5*epje;
    check(isequal(info.tlm(:, 1).', repmat(0:tileCount-1, 1, partsPerTile)), ...
        'Incorrect profile TLM tile order or count.');
    check(all(info.tlm(:, 2) >= 14), 'Invalid tile-part length.');
    check(all(info.tlm_style == 64+32*epje),'Incorrect profile TLM entry format.');
    check(epje || isscalar(info.tlm_style),'The NPJE prototype requires one TLM.');
    info.profile = profile;
    info.layers = 20; info.resolutions = 6; info.tile_count = tileCount;
end

function check(ok,message)
    if ~ok, error('nfx:JPEG2000Profile','%s',message); end
end
