classdef VersionTest < NfxTest
    %VersionTest - Product identity is independent of optional components
    methods (Test)
        function productIdentity(t)
            [v, gateways] = nfx.version();
            t.verifyMatches(v, '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$');
            t.verifyEqual(nfx.version(), v);
            t.verifyClass(gateways.reader.available, 'logical');
            t.verifyClass(gateways.openjpeg.available, 'logical');
            t.verifyClass(gateways.reader.version, 'char');
            t.verifyClass(gateways.openjpeg.version, 'char');
            t.verifyNotEqual(v, version);
        end
    end

    methods (Test, TestTags = {'NativeReader'})
        function linkedReader(t)
            [v, gateways] = nfx.version();
            t.verifyEqual(gateways.reader, struct('available', true, ...
                'version', v, 'info', 'nfx-reader/5'));
        end
    end

    methods (Test, TestTags = {'OpenJPEGMex'})
        function codecGateway(t)
            [v, gateways] = nfx.version();
            t.verifyEqual(gateways.openjpeg, struct('available', true, ...
                'version', v, 'info', '2.5.4'));
        end
    end
end
