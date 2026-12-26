function supported = hasOpenJPEGRegions()
    %hasOpenJPEGRegions - Earlier 2.5.4 adapters have no region operation
    supported = false;
    try
        nfx.internal.requireOpenJPEGMex();
        supported = isequal(nfx.internal.openjpegMex('regions'), true);
    catch
        % Retain compatibility for full-image reads using the old adapter.
    end
end
