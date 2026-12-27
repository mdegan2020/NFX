classdef GeoSDELoopTest < NfxTest
    % Independent layouts for STDI-0002 Vol. 1, Tables P-13 and P-14.
    properties (TestParameter)
        tag = {'SOURCB', 'SNSPSB'}
        pointCount = {0, 1, 2, 3}
        zone = {-999, -1, 0, 1, 9999}
        badOrigin = {-1, 1.5}
    end

    methods (Test)
        function omittedPolygonIsDifferentFromEmptyPolygon(t, tag, pointCount)
            [tre, bytes] = fixturePublishedTRE(tag);
            t.assertTrue(tre.validate().valid);
            [~, ok] = tre.deserialize(bytes);
            t.assertTrue(ok);
            [polygons, layout] = footprints(tre);
            polygon = polygons(1);
            polygon.points = polygon.points(1:pointCount);
            if strcmp(tag, 'SOURCB')
                tre.sources.polygons = polygon;
                start = 22;
            else
                tre.sensors.polygons = polygon;
                start = 3;
            end
            t.verifyFalse(tre.validate().valid);
            invalid = [bytes(1:start-1) uint8(sprintf('01%03d', pointCount)) ...
                uint8(layout(6:5 + 30 * pointCount)) bytes(start+2:end)];
            reject(t, tre, invalid);
        end

        function sourceHasIndependentNestedLoops(t)
            [source, bytes] = mapSource();
            t.verifyEqual(source.payload(), bytes);
            [copy, ok, status] = nfx.SOURCB.deserialize(bytes);
            t.assertTrue(ok, status.message);
            t.verifyEqual(copy.sources, source.sources);
            t.verifyEqual(copy.payload(), bytes);
            t.verifyEmpty(copy.sources(2).magnetic);
            t.verifyEqual(copy.sources(1).insets(2).tsr, 32);
            reject(t, source, [bytes(1:21) uint8('99') bytes(24:end)]);
            reject(t, source, [bytes(1:23) uint8('999') bytes(27:end)]);
            reject(t, source, bytes(1:end-886));
            reject(t, source, bytes(1:end-1));
        end

        function malformedLoopSchemasFailAtConstruction(t)
            source = mapSource().sources(1);
            t.verifyError(@() nfx.SOURCB(sources=rmfield(source, 'prt')), ...
                'nfx:TREEntries');
            for name = {'polygons', 'magnetic', 'legends', 'insets'}
                bad = source;
                bad.(name{1}) = bad.(name{1}).';
                t.verifyError(@() nfx.SOURCB(sources=bad), 'nfx:TREEntries');
            end
            source.polygons(1).points = rmfield(source.polygons(1).points, 'lat');
            t.verifyError(@() nfx.SOURCB(sources=source), 'nfx:TREEntries');

            sensor = sensorParameters().sensors(1);
            t.verifyError(@() nfx.SNSPSB(sensors=rmfield(sensor, 'act')), ...
                'nfx:TREEntries');
            for name = {'polygons', 'bands', 'auxiliary'}
                bad = sensor;
                bad.(name{1}) = bad.(name{1}).';
                t.verifyError(@() nfx.SNSPSB(sensors=bad), 'nfx:TREEntries');
            end
            sensor.polygons(1).points = rmfield(sensor.polygons(1).points, 'lon');
            t.verifyError(@() nfx.SNSPSB(sensors=sensor), 'nfx:TREEntries');
        end

        function sourceConditionalFields(t)
            source = fixturePublishedTRE('SOURCB');
            source.sources.cdv10 = "";
            t.verifyTrue(source.validate().valid);
            source.sources.cdv10 = '20300101';
            t.verifyFalse(source.validate().valid);
            source.sources.qss = 'R';
            t.verifyTrue(source.validate().valid);
            source.sources.qod = 'Y';
            t.verifyFalse(source.validate().valid);
            source.sources.cdv10 = '';
            t.verifyTrue(source.validate().valid);
            source.sources.qod = 'N';
            t.verifyFalse(source.validate().valid);

            [source, ~] = mapSource();
            for field = {'unisqu', 'unipci', 'unihke'}
                bad = source;
                bad.sources(1).(field{1}) = '   ';
                t.verifyFalse(bad.validate().valid, field{1});
            end
            source.sources(1).magnetic(1).unigca = '';
            t.verifyFalse(source.validate().valid);
        end

        function gridDependsOnCode(t)
            tre = fixturePublishedTRE('SOURCB');
            tre.sources.grn = 'Grid';
            t.verifyFalse(tre.validate().valid);
            tre.sources.grn = '';
            tre.sources.zna = 1;
            t.verifyFalse(tre.validate().valid);
        end

        function zoneMayBeNegative(t, zone)
            [tre, bytes] = fixturePublishedTRE('SOURCB');
            tre.sources.grd = 'UT';
            tre.sources.zna = zone;
            bytes(end-88:end-86) = uint8('UT ');
            bytes(end-5:end-2) = uint8(sprintf('%04d', zone));
            t.verifyEqual(tre.payload(), bytes);
            [copy, ok, status] = nfx.SOURCB.deserialize(bytes);
            t.assertTrue(ok, status.message);
            t.verifyEqual(copy.sources.zna, zone);
        end

        function unsignedOriginsAndZoneDefaultUseOnlyDigits(t)
            [tre, bytes] = fixturePublishedTRE('SOURCB');
            tre.sources.xor = -0.0;
            tre.sources.yor = -0.0;
            tre.sources.zna = -0.0;
            t.verifyEqual(tre.payload(), bytes);
            bytes(end-118) = uint8('-');
            reject(t, tre, bytes);
        end

        function originsAreUnsignedMetres(t, badOrigin)
            [tre, bytes] = fixturePublishedTRE('SOURCB');
            for field = {'xor', 'yor'}
                source = tre.sources;
                source.(field{1}) = badOrigin;
                t.verifyError(@() nfx.SOURCB(sources=source), 'nfx:Metadata');
                invalid = bytes;
                start = numel(bytes) - 118 + 15 * strcmp(field{1}, 'yor');
                if badOrigin < 0
                    word = '-00000000000001';
                else
                    word = '0000000000001.5';
                end
                invalid(start:start+14) = uint8(word);
                reject(t, tre, invalid);
            end
        end

        function sensorContainsEveryMeasurementAndAuxiliaryType(t)
            [tre, bytes] = sensorParameters();
            t.verifyEqual(tre.payload(), bytes);
            [copy, ok, status] = nfx.SNSPSB.deserialize(bytes);
            t.assertTrue(ok, status.message);
            t.verifyEqual(copy.sensors, tre.sensors);
            t.verifyEmpty(copy.sensors(2).auxiliary);
            t.verifyEqual(copy.payload(), bytes);
            for field = {'uninoa', 'uniang', 'unialt', 'unisae', ...
                    'unirpy', 'unipxt', 'unispe'}
                bad = tre;
                bad.sensors(1).(field{1}) = '';
                t.verifyFalse(bad.validate().valid, field{1});
            end
            for field = {'ang', 'sel', 'pit', 'pxt', 'pis'}
                bad = tre;
                bad.sensors(1).(field{1}) = NaN;
                t.verifyFalse(bad.validate().valid, field{1});
            end
            tre.sensors(1).auxiliary(1).apa = "";
            t.verifyTrue(tre.validate().valid);
            tre.sensors(1).auxiliary(1).apa = 'Orphan';
            t.verifyFalse(tre.validate().valid);
        end

        function sensorIdentifiersAreUniqueWithinEachScene(t)
            [tre, bytes] = sensorParameters();
            other = tre;
            other.sensors(2) = tre.sensors(1);
            t.verifyTrue(other.validate().valid);
            bad = tre;
            bad.sensors(1).bands(2).bid = 1;
            t.verifyFalse(bad.validate().valid);
            bad = tre;
            bad.sensors(1).auxiliary(2).api = "COUNT ";
            t.verifyFalse(bad.validate().valid);

            % Change only the on-wire IDs, keeping all counts and widths.
            band = strfind(char(bytes), '000020070108000');
            t.assertNumElements(band, 1);
            invalid = bytes;
            invalid(band:band+4) = uint8('00001');
            reject(t, tre, invalid);
            id = strfind(char(bytes), 'SCALE');
            t.assertNumElements(id, 1);
            invalid = bytes;
            invalid(id:id+4) = uint8('COUNT');
            reject(t, tre, invalid);
            invalid = bytes;
            invalid(id+20) = uint8('X');
            reject(t, tre, invalid);
            reject(t, tre, bytes(1:id+27));
            reject(t, tre, bytes(1:end-160));
        end

        function filePreservesNestedDescriptions(t)
            [source, sourceBytes] = mapSource();
            [sensor, sensorBytes] = sensorParameters();
            [file, image] = fixtureFile();
            file = file.replaceImage(1, image + source + sensor);
            path = fullfile(t.folder, 'descriptions.ntf');
            file.write(path);
            [copy, ok, status] = nfx.File.read(path, readAll=true);
            t.assertTrue(ok, status.message);
            [a, ok] = copy.images(1).SOURCB();
            t.assertTrue(ok);
            t.verifyEqual(a.payload(), sourceBytes);
            [b, ok] = copy.images(1).SNSPSB();
            t.assertTrue(ok);
            t.verifyEqual(b.payload(), sensorBytes);
            output = fullfile(t.folder, 'descriptions-copy.ntf');
            copy.write(output);
            t.verifyEqual(readBytes(output), readBytes(path));
        end
    end
end

function reject(t, tre, bytes)
    [copy, ok, status] = tre.deserialize(bytes);
    t.assertFalse(ok);
    t.verifyNotEmpty(status.code);
    if isa(tre, 'nfx.SOURCB')
        t.verifyEmpty(copy.sources);
    else
        t.verifyEmpty(copy.sensors);
    end
end

function [polygons, layout] = footprints(tre)
    % Both tags share the same polygon fields. Open and closed are legal.
    corners = [-2 4; -1 4; -1 3; -2 3];
    points = repmat(tre.pointsEntry(), 1, 4);
    for k = 1:4
        points(k).lon = corners(k, 1);
        points(k).lat = corners(k, 2);
    end
    polygons = repmat(tre.polygonsEntry(), 1, 2);
    polygons(1).points = points;
    polygons(2).points = points([1:4 1]);
    open = sprintf('%015d', [-2 4 -1 4 -1 3 -2 3]);
    layout = ['02004' open '005' open sprintf('%015d', [-2 4])];
end

function [tre, bytes] = mapSource()
    [tre, minimal] = fixturePublishedTRE('SOURCB');
    s = tre.sources;
    [s.polygons, polygons] = footprints(tre);
    s.prt = 'BASE'; s.nam = 'SHEET'; s.cdv27 = '20281002';
    s.srn = 'SERIES'; s.sca = 25000;
    s.unisqu = 'KM2'; s.squ = 456; s.unipci = 'M'; s.pci = 20;
    s.wpc = 42; s.nst = 3; s.unihke = 'M'; s.hke = 1.5;
    s.lonhke = -20; s.lathke = 21;
    s.qss = 'R'; s.cdv10 = '20300101';
    mag = nfx.SOURCB.magneticEntry();
    mag.cdv30 = '20240101'; mag.rat = -1.5; mag.gma = 2;
    s.magnetic = [mag mag];
    s.magnetic(1).longma = -22; s.magnetic(1).latgma = 23;
    s.magnetic(1).unigca = 'DEG'; s.magnetic(1).gca = 1.25;
    s.magnetic(2).cdv30 = '20250101';
    s.legends = repmat(nfx.SOURCB.legendsEntry(), 1, 2);
    s.legends(1).bad = 'FIRST'; s.legends(2).bad = 'SECOND';
    s.dvr = 'HEIGHT'; s.vdcdvr = 'MSL';
    s.sda = 'DEPTH'; s.vdcsda = 'MSL';
    s.prj = [1 -2.5]; s.xor = 500000; s.yor = 10000000;
    s.grd = 'UT'; s.grn = 'UTM'; s.zna = 11;
    fields = {'ntl', 'ttl', 'nvl', 'tvl', 'ntr', 'ttr', 'nvr', 'tvr', ...
        'nrl', 'trl', 'nsl', 'tsl', 'nrr', 'trr', 'nsr', 'tsr'};
    s.insets = repmat(nfx.SOURCB.insetsEntry(), 1, 2);
    for k = 1:2
        s.insets(k).int = sprintf('INSET%d', k);
        s.insets(k).ins_sca = 1000 * k;
        for j = 1:16
            s.insets(k).(fields{j}) = (k - 1) * 16 + j;
        end
    end
    tre = nfx.SOURCB(is_sca=tre.is_sca, cpatch='COLOR', ...
        sources=[s tre.sources]);

    % Field widths are from P-14. Reuse only the *literal* short layout
    % from fixturePublishedTRE for the second source, with all loops off.
    first = [polygons sprintf('%-10s%-20s%-7s%-20s', 'BASE', 'MAP', '1', ...
        'SHEET') '0292026100220281002' sprintf('%-80s', 'SERIES') ...
        '000025000KM20000000456M  0020042003M  0001.5' ...
        sprintf('%015d', [-20 21]) 'RN20300101' ...
        sprintf('%-80s%-80s', 'UNRESTRICTED', 'UNCOPYRIGHTED') ...
        '0220240101DEG-00001.5DEG00000002' sprintf('%015d', [-22 23]) ...
        'DEG00001.2520250101DEG-00001.5DEG00000002' blanks(33) ...
        '02FIRST     SECOND    ' ...
        sprintf('%-80sWGE %-80sWE %-80sMSL %-80sMSL %-80sTC2', ...
            'WGS 84', 'WGS 84', 'HEIGHT', 'DEPTH', 'Transverse Mercator') ...
        '000000000000001-000000000002.5' ...
        sprintf('%015d', [500000 10000000]) 'UT UTM' blanks(77) '001102' ...
        'INSET1    000001000' sprintf('%015d', 1:16) ...
        'INSET2    000002000' sprintf('%015d', 17:32)];
    bytes = [uint8(['000050000COLOR     02' first]) minimal(22:end)];
end

function [tre, bytes] = sensorParameters()
    [tre, minimal] = fixturePublishedTRE('SNSPSB');
    s = tre.sensors;
    [s.polygons, polygons] = footprints(tre);
    b = nfx.SNSPSB.bandsEntry();
    b.bid = 2; b.ws1 = 701; b.ws2 = 8000;
    s.bands(2) = b;
    s.rey = 1.5; s.gsx = 2; s.gsy = 3;
    s.gsl = 'STATION'; s.sid = 'SCENE';
    s.uninoa = 'DEG'; s.noa = -1.5; s.uniang = 'DEG'; s.ang = 30;
    s.unialt = 'M'; s.alt = 4000;
    s.unisae = 'DEG'; s.saz = 45; s.sel = 60;
    s.unirpy = 'DEG'; s.rol = -1; s.pit = 2; s.yaw = 3;
    s.unipxt = 'S'; s.pxt = 0.125;
    s.unispe = 'DEG/S'; s.ros = -4; s.pis = 5; s.yas = 6;
    a = repmat(nfx.SNSPSB.auxiliaryEntry(), 1, 3);
    a(1).api = 'COUNT'; a(1).apf = 'I'; a(1).apn = -7;
    a(2).api = 'SCALE'; a(2).apf = 'R'; a(2).uniapx = 'M'; a(2).apr = 1.25;
    a(3).api = 'LABEL'; a(3).apf = 'A'; a(3).apa = ['caf' char(233)];
    s.auxiliary = a;
    tre.sensors = [s tre.sensors];

    first = [polygons '02000010040000700000020070108000' ...
        'M  0000010001.5000002000003STATION     ' ...
        'TEST    CAMERA  PAN L1   SCENE     20261002123456.123' ...
        'DEG-0001.5DEG0000030M  000004000+000001.00-000002.00' ...
        'DEG00000450000060DEG-00000100000020000003' ...
        'S  0000000000.125DEG/S  ' sprintf('%022d', [-4 5 6]) ...
        '003COUNT' blanks(15) 'I' blanks(7) '-000000007' ...
        'SCALE' blanks(15) 'RM      00000000000000001.25' ...
        'LABEL' blanks(15) 'A' blanks(7) 'caf' char(233) blanks(16)];
    bytes = [uint8(['02' first]) minimal(3:end)];
end
