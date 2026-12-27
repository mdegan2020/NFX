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
    [expected, comrat, valid] = jpeg2000Metadata(profile, l.bands, samples, byteCount);
    if ~valid || ~isequal(expected, payload) || ~strcmp(comrat, l.comrat)
        status.code = 'MalformedFile';
        status.message = 'J2KLRA or COMRAT disagrees with the image layout or codestream length.';
        return
    end
    ok = true;
end
