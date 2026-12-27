function [profile, ok, status] = readJPEG2000Profile(entry, payload, byteCount)
    %readJPEG2000Profile - Check original layer metadata against stored LI
    profile = 'NPJE'; ok = false;
    status = nfx.internal.readStatus();
    status.scope = 'image'; status.offset = entry.location.dataOffset;
    [layers, valid, child] = nfx.J2KLRA.deserialize(payload);
    if ~valid || ~any(layers.orig == [0 2])
        status.code = 'UnsupportedFeature';
        status.message = ['Only original NPJE/EPJE layer metadata is supported. ' child.message];
        return
    end
    if layers.orig == 2, profile = 'EPJE'; end
    l = entry.layout;
    samples = l.nrows * l.ncols * l.bands;
    % BPJ2K01.20 Tables 8-2 and 8-3 specify approximate COMRAT and
    % target rates. Producers need not use our encoder's layer ladder.
    rate = 8 * byteCount / samples;
    valid = layers.nlevels_o == 5 && layers.nbands_o == l.bands && ...
        layers.nlayers_o == 20 && all(layers.bitrate > 0) && ...
        all(diff(layers.bitrate(1:end-1)) >= 0) && ...
        rate > 0 && rate <= 37 && ...
        (strcmp(l.comrat, sprintf('N%03d', round(10 * rate))) || ...
         strcmp(l.comrat, sprintf('N%03d', floor(10 * rate))));
    if ~valid
        status.code = 'MalformedFile';
        status.message = 'J2KLRA or COMRAT disagrees with the image layout or codestream length.';
        return
    end
    ok = true;
end
