function [value, gateways] = version() %#codegen
    %version - Report the NFX release and optionally the native builds
    %   V = nfx.version() returns the MATLAB implementation version as a
    %   character row. This form does not load any optional binaries.
    %
    %   [V, G] = nfx.version() also probes G.reader and G.openjpeg in
    %   MATLAB. Each reports available, version and info. An empty version
    %   means the build is unavailable or predates version reporting.
    %   The info fields hold the reader ABI and OpenJPEG version respectively.
    %   Availability does not imply support for every decoder operation.
    %
    %   See also nfx.File.read, nfx.JPEG2000
    value = '1.0.0-dev.1';
    if nargout > 1
        if coder.target('MATLAB')
            gateways = nfx.internal.gatewayVersions();
        else
            error('nfx:HostOnly', 'Gateway reporting requires MATLAB.');
        end
    end
end
