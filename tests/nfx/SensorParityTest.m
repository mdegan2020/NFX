classdef SensorParityTest < NfxTest
    %SensorParityTest - Appendix Z alternate forms and lossless readback
    properties (TestParameter)
        generation = struct('both', '20240229235959.999', ...
            'day', '20240229----------', 'clock', '--------000000.001', ...
            'unknown', '------------------')
        invalidGeneration = {'0020230229120001.000', '0020240229240000.000', ...
            '0020240229126060.000', '002024----120001.000', ...
            '0020240229          ', '01--------120001.000', ...
            '0120240229----------', '0120240229235959.99 '}
        badTarget = {'11c00.01', '11c01.0', '11c02.1', '11c1..1', ...
            '11c+1.01', '11c 1.01', '11c01.1a', '11c1.1.2', '11c01.-1'}
        numericRow = {'-1.2e+3', ' +.12 ', '2.E1', '0e-999', '1e-323'}
        textRow = {'1,2,3', '1,234', '0x123', '1+0i', '1e-999', '1e999', ...
            '1 2', '1e+', '++2', ' ', '1.2.3'}
        target = struct('point', '11c', 'time', '12d', 'pixel', '13e', ...
            'extra', '15d')
    end
    methods (Test)
        function zeroCountPreservesEachField(t, generation)
            bytes = fullSensor().payload();
            bytes(185:204) = uint8(['00' generation]);
            [obj, ok, s] = nfx.SENSRB.deserialize(bytes);
            t.assertTrue(ok, s.message);
            t.verifyEqual(obj.generation_count, 0, AbsTol=0);
            t.verifyEqual(obj.generation_date, strrep(generation(1:8), '--------', ''));
            t.verifyEqual(obj.generation_time, strrep(generation(9:18), '----------', ''));
            t.verifyEqual(obj.payload(), bytes);
            obj.sensor = 'EDITED';
            edited = obj.payload();
            t.verifyEqual(edited(185:204), bytes(185:204));
        end

        function invalidGenerationFails(t, invalidGeneration)
            bytes = fullSensor().payload();
            bytes(185:204) = uint8(invalidGeneration);
            [~, ok] = nfx.SENSRB.deserialize(bytes);
            t.verifyFalse(ok);
        end

        function writerHonorsUnadjustedFields(t)
            item = fixtureSensor();
            item.generation_date = '20240229';
            t.verifyEqual(inspectSENSRB(item.payload()).general.generation_date, '20240229');
            item.generation_time = '235959.999';
            t.verifyEqual(inspectSENSRB(item.payload()).general.generation_time, '235959.999');
            item.generation_date = '20230229';
            t.verifyFalse(item.validate().valid);
        end

        function paddedCountersIdentifyOneSigmaTarget(t, target)
            original = fullSensor();
            original.additional_parameter_data = nfx.SENSRB.additionalParameter( ...
                'NUMERIC', "12345", 5);
            bytes = original.payload();
            bytes(1069:1100) = uint8([target '01.1    ' target '1.001   0.00000E00']);
            [obj, ok, s] = nfx.SENSRB.deserialize(bytes);
            t.assertTrue(ok, s.message);
            entry = obj.uncertainty_data(1);
            t.verifyEqual(entry.uncertainty_first_type, [target '1.1']);
            t.verifyEqual(entry.uncertainty_second_type, [target '1.1']);
            t.verifyEqual(entry.uncertainty_value, 1e-100, AbsTol=0);
            t.verifyEqual(obj.payload(), bytes);
            obj.sensor = 'EDITED';
            edited = inspectSENSRB(obj.payload());
            t.verifyEqual(strtrim(edited.uncertainties(1).first), [target '1.1']);
        end

        function invalidCounterFails(t, badTarget)
            bytes = fullSensor().payload();
            bytes(1069:1079) = uint8(sprintf('%-11s', badTarget));
            [~, ok] = nfx.SENSRB.deserialize(bytes);
            t.verifyFalse(ok);
        end

        function signedWireZeroKeepsPositiveSigma(t)
            bytes = fullSensor().payload();
            bytes(1069:1100) = uint8('11c01.1    11c1.001   -0.0000E00');
            [sensor, ok, s] = nfx.SENSRB.deserialize(bytes);
            t.assertTrue(ok, s.message);
            t.verifyEqual(sensor.uncertainty_data(1).uncertainty_value, 1e-100, AbsTol=0);
            t.verifyEqual(sensor.payload(), bytes);
        end

        function twoDistinctTargetsKeepZeroCorrelation(t)
            bytes = fullSensor().payload();
            bytes(1069:1100) = uint8('12d01.1    12d1.002   0.00000E00');
            [sensor, ok, s] = nfx.SENSRB.deserialize(bytes);
            t.assertTrue(ok, s.message);
            t.verifyEqual(sensor.uncertainty_data(1).uncertainty_value, 0, AbsTol=0);
            t.verifyEqual(sensor.payload(), bytes);
        end

        function decimalParameterTarget(t, numericRow)
            [sensor, bytes] = targetParameter(numericRow);
            t.verifyTrue(sensor.validate().valid);
            [restored, ok, s] = nfx.SENSRB.deserialize(bytes);
            t.assertTrue(ok, s.message);
            t.verifyEqual(restored.payload(), bytes);
        end

        function nonnumericParameterTarget(t, textRow)
            [sensor, bytes, ordinary] = targetParameter(textRow);
            t.verifyFalse(sensor.validate().valid);
            [~, ok, s] = nfx.SENSRB.deserialize(bytes);
            t.verifyFalse(ok);
            t.verifyEqual(s.code, 'InvalidMetadata');
            [restored, ok, s] = nfx.SENSRB.deserialize(ordinary);
            t.assertTrue(ok, s.message);
            t.verifyEqual(restored.payload(), ordinary);
        end

        function remapThenRewritePhysicalGroup(t)
            sensor = fixtureSensor();
            sensor.time_stamped_data = [ ...
                nfx.SENSRB.timeSeries('10a', [1 2], [10 20]), ...
                nfx.SENSRB.timeSeries('10b', 3, 30), ...
                nfx.SENSRB.timeSeries('10a', [2 1], [21 40])];
            sensor.uncertainty_data = nfx.SENSRB.uncertainty('12d3.2', 0.1, '12d2.1');
            bytes = sensor.payload();
            bytes(end-34:end-13) = uint8('12d03.0002 12d002.1   ');
            [decoded, ok, s] = nfx.SENSRB.deserialize(bytes);
            t.assertTrue(ok, s.message);
            t.verifyEqual(decoded.uncertainty_data.uncertainty_first_type, '12d1.4');
            t.verifyEqual(decoded.uncertainty_data.uncertainty_second_type, '12d2.1');
            t.verifyEqual(decoded.payload(), bytes);
            [file, image] = fixtureFile();
            file = file.replaceImage(1, image.removeTRE(1) + decoded);
            source = fullfile(t.folder, 'source.ntf');
            file.write(source);
            [copy, ok, s] = nfx.File.read(source);
            t.assertTrue(ok, s.message);
            [item, ok, s] = copy.images.SENSRB();
            t.assertTrue(ok, s.message);
            t.verifyEqual(item.physicalRecords().payload, bytes);
            dest = fullfile(t.folder, 'rewrite.ntf');
            copy.write(dest);
            t.verifyEqual(readBytes(dest), readBytes(source));
        end
    end
end

function [sensor, bytes, ordinary] = targetParameter(word)
    sensor = fullSensor();
    sensor.additional_parameter_data = nfx.SENSRB.additionalParameter( ...
        'ARBITRARY', string(word), numel(word));
    ordinary = sensor.payload();
    bytes = ordinary;
    bytes(1069:1079) = uint8('15d01.1    ');
    sensor.uncertainty_data(1).uncertainty_first_type = '15d1.1';
end
