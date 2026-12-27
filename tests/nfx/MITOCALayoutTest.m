classdef MITOCALayoutTest < NfxTest
    % STDI-0002 Vol. 1, Appendix O, section O.4.1.6 and Table O-1.
    properties (TestParameter)
        look = struct('omitted', NaN, 'corners', 0, 'image', 9)
        volume = {0, 4}
        indexType = {0, 1, 2}
        partial = {'---------------------', '----------W1230000.00', ...
            '+12.000000-----------', 'N1200--.--W1230000.00', ...
            'N120000.00-----------', '-----------123.000000', ...
            '+12.0------123.000000'}
    end

    methods (Test)
        function layoutMatrix(t, look, volume, indexType)
            [tre, expected] = toc(look, volume, indexType);
            t.verifyEqual(tre.payload(), expected);
            [copy, ok, status] = nfx.MITOCA.deserialize(expected);
            t.assertTrue(ok, status.message);
            t.verifyEqual(copy.look_composite_index, look);
            t.verifyEqual(copy.volume_composite_index, volume);
            t.verifyEqual(copy.components, tre.components);
            t.verifyEqual(copy.payload(), expected);
            reject(t, expected(1:end-1));
        end

        function omittedLookAndOptionalID(t)
            [tre, bytes] = toc(NaN, 0, 0);
            tre.look_corner_1 = "";
            t.verifyTrue(tre.validate().valid);
            tre.look_corner_1 = tre.volume_corner_1;
            t.verifyFalse(tre.validate().valid);
            tre.look_corner_1 = '';
            tre.look_composite_id = 'L';
            t.verifyFalse(tre.validate().valid);
            reject(t, [bytes(1:14) uint8('001L') bytes(18:end)]);

            tre = toc(0, 0, 0);
            tre.look_composite_id = '  ';
            t.verifyFalse(tre.validate().valid);
            tre.look_composite_id = '';
            tre.look_corner_4 = '';
            t.verifyFalse(tre.validate().valid);
        end

        function unknownGeographyIsPreservedLiterally(t, partial)
            [tre, bytes] = toc(9, 4, 2);
            tre.look_corner_1 = partial;
            tre.volume_corner_1 = partial;
            tre.components(2).component_corner_1 = partial;
            for marker = {'LOOK', 'VOL', 'B22002'}
                pos = strfind(char(bytes), marker{1}) + numel(marker{1});
                t.assertNumElements(pos, 1);
                bytes(pos:pos+20) = uint8(partial);
            end
            t.verifyEqual(tre.payload(), bytes);
            [copy, ok, status] = nfx.MITOCA.deserialize(bytes);
            t.assertTrue(ok, status.message);
            t.verifyEqual(copy.look_corner_1, partial);
            t.verifyEqual(copy.volume_corner_1, partial);
            t.verifyEqual(copy.components(2).component_corner_1, partial);
            t.verifyEqual(copy.payload(), bytes);
        end

        function unknownHalfDoesNotHideInvalidKnownHalf(t)
            for corner = {'----------W1800000.00', '+91.000000-----------', ...
                    '----------X1230000.00', 'N1260--.--W1230000.00', ...
                    '----------+123-000000', '--------------------'}
                tre = toc(9, 4, 1);
                tre.look_corner_1 = corner{1};
                t.verifyFalse(tre.validate().valid, corner{1});
            end
        end

        function identifiersAndSubheaderIndexes(t)
            [tre, bytes] = toc(9, 4, 1);
            pos = strfind(char(bytes), 'B22002');
            t.assertNumElements(pos, 1);
            for word = {'A11002', '   002', 'B22001', 'B22000'}
                invalid = bytes;
                invalid(pos:pos+5) = uint8(word{1});
                reject(t, invalid);
            end
            tre.components(2).component_id = 'A11';
            t.verifyFalse(tre.validate().valid);
            tre.components(2).component_id = 'B';
            t.verifyFalse(tre.validate().valid);
            tre.components(2).component_id = 'B22';
            tre.components(2).ish_index = NaN;
            t.verifyFalse(tre.validate().valid);
            tre = toc(NaN, 0, 0);
            tre.components(1).ish_index = 1;
            t.verifyFalse(tre.validate().valid);
        end

        function pixelOffsetsUseZeroBasedVolumeCoordinates(t)
            [tre, bytes] = toc(0, 4, 2);
            tre.components(1).upper_left_row = tre.num_rows - 1;
            tre.components(2).lower_left_col = tre.num_cols - 1;
            t.verifyTrue(tre.validate().valid);
            tre.components(1).upper_left_row = tre.num_rows;
            t.verifyFalse(tre.validate().valid);
            tre.components(1).upper_left_row = 0;
            tre.components(2).lower_left_col = tre.num_cols;
            t.verifyFalse(tre.validate().valid);
            reject(t, [bytes(1:end-8) uint8('00000150')]);
            tre.components(2).lower_left_col = NaN;
            t.verifyFalse(tre.validate().valid);
            tre = toc(0, 0, 2);
            tre.components(2).lower_left_col = 0;
            t.verifyFalse(tre.validate().valid);
        end

        function corruptSharedLayout(t)
            [tre, bytes] = toc(9, 4, 1);
            t.verifyError(@() nfx.MITOCA(components=tre.components.'), ...
                'nfx:TREEntries');
            pos = strfind(char(bytes), '0031A11');
            t.assertNumElements(pos, 1);
            for word = {'0001', '9991', '0033', '0021'}
                invalid = bytes;
                invalid(pos:pos+3) = uint8(word{1});
                reject(t, invalid);
            end
            for n = [5 12 16 20 100 pos+2 pos+3 pos+4 pos+95 pos+155]
                reject(t, bytes(1:n));
            end
        end

        function componentCountCanReach999WithShortEntries(t)
            tre = fixturePublishedTRE('MITOCA');
            entries = repmat(tre.components, 1, 999);
            for k = 1:999
                entries(k).component_id = sprintf('%03d', k);
            end
            tre.components = entries;
            bytes = tre.payload();
            [copy, ok, status] = nfx.MITOCA.deserialize(bytes);
            t.assertTrue(ok, status.message);
            t.verifyNumElements(copy.components, 999);
            t.verifyEqual(copy.components(999).component_id, '999');
            tre.components = [entries entries(1)];
            t.verifyFalse(tre.validate().valid);
        end
    end
end

function reject(t, bytes)
    [copy, ok, status] = nfx.MITOCA.deserialize(bytes);
    t.verifyFalse(ok);
    t.verifyEmpty(copy.components);
    t.verifyNotEmpty(status.code);
end

function [tre, bytes] = toc(look, volume, indexType)
    % The ID width and index type occur only once before the component loop.
    geo = {'+12.000000-123.000000', '+12.000000-122.000000', ...
        '+11.000000-122.000000', '+11.000000-123.000000'};
    dms = {'N120000.00W1230000.00', 'N120000.00W1220000.00', ...
        'N110000.00W1220000.00', 'N110000.00W1230000.00'};
    corners = {'', '', '', ''};
    id = '';
    if isnan(look)
        lookPart = '---000';
    else
        corners = geo;
        if look == 0
            lookPart = ['000000' geo{:}];
        else
            id = 'LOOK';
            lookPart = ['009004LOOK' geo{:}];
        end
    end
    c = repmat(nfx.MITOCA.componentsEntry(), 1, 2);
    c(1).component_id = 'A11';
    c(2).component_id = 'B22';
    for k = 1:4
        field = sprintf('component_corner_%d', k);
        c(1).(field) = geo{k};
        c(2).(field) = dms{k};
    end
    c(1).component_index_type = indexType;
    c(2).component_index_type = indexType;
    indices = {'', ''};
    if indexType ~= 0
        c(1).ish_index = 1;
        c(2).ish_index = 2;
        indices = {'001', '002'};
    end
    offsets = {'', ''};
    if volume ~= 0
        fields = {'upper_left_row', 'upper_left_col', 'upper_right_row', ...
            'upper_right_col', 'lower_right_row', 'lower_right_col', ...
            'lower_left_row', 'lower_left_col'};
        for k = 1:8
            c(1).(fields{k}) = k - 1;
            c(2).(fields{k}) = k + 7;
        end
        offsets = {sprintf('%08d', 0:7), sprintf('%08d', 8:15)};
    end
    % Volume numbers count across looks. NUM_VOLUMES covers just this look.
    tre = nfx.MITOCA(scene_type=1, scene_id='SCENE', ...
        look_composite_index=look, look_composite_id=id, ...
        look_corner_1=corners{1}, look_corner_2=corners{2}, ...
        look_corner_3=corners{3}, look_corner_4=corners{4}, ...
        num_volumes=2, look_instance=3, volume_num=7, ...
        sensor_id='CAMERA', sensor_id_type='EO', mplan='001', ...
        volume_composite_index=volume, volume_composite_id='VOL', ...
        volume_corner_1=dms{1}, volume_corner_2=dms{2}, ...
        volume_corner_3=dms{3}, volume_corner_4=dms{4}, ...
        components_flag=double(indexType ~= 0), num_rows=100, ...
        num_cols=150, dsr=3.5, components=c);

    bytes = uint8(['001005SCENE' lookPart '000002000003000007CAMERAEO  001' ...
        sprintf('%03d', volume) '003VOL' dms{:} '002' ...
        sprintf('%d', indexType ~= 0) '00000100000001500003.50003' ...
        sprintf('%d', indexType) 'A11' indices{1} geo{:} offsets{1} ...
        'B22' indices{2} dms{:} offsets{2}]);
end
