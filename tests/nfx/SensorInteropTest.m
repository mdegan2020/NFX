classdef SensorInteropTest < NfxTest
    %SensorInteropTest - Alternative Appendix Z values and record boundaries
    properties (TestParameter)
        badLatitude = {'000038.8845', '+00091.0000', '+00003E0001', ...
            '+00038. 845', '+00.38.8845', '+00038.884 '}
        badCount = {'+1', ' 1', '1.'}
        badTransform = {'------------', ' 1.0000E+000', ' 1.00 E+0001', ...
            '0.1000000E01', ' 1000000E-06', '1.00000E+0 0', '00000001.00 '}
    end
    methods (Test)
        function signedCoordinatesPreserveOriginalDigits(t)
            bytes = fixtureSensor().payload();
            bytes(236:258) = uint8('+00038.8845-000077.0333');
            [value, ok, status] = nfx.SENSRB.deserialize(bytes);
            t.assertTrue(ok, status.message);
            t.verifyEqual(value.latitude_or_x, 38.8845, AbsTol=0);
            t.verifyEqual(value.longitude_or_y, -77.0333, AbsTol=0);
            t.verifyEqual(value.payload(), bytes);
            value.latitude_or_x = 42;
            edited = inspectSENSRB(value.payload());
            t.verifyEqual(str2double(edited.fields.i06a), 42, AbsTol=0);
        end

        function malformedCoordinatesFail(t, badLatitude)
            bytes = fixtureSensor().payload();
            bytes(236:246) = uint8(badLatitude);
            [~, ok] = nfx.SENSRB.deserialize(bytes);
            t.verifyFalse(ok);
        end

        function preserveEarlyBreaksAndDuplicateTimes(t)
            records = splitSensor();
            [value, ok, status] = nfx.SENSRB.deserializeRecords(records);
            t.assertTrue(ok, status.message);
            t.verifyEqual(value.physicalRecords(), records);
            t.verifyEqual(value.time_stamped_data.time_stamp_time, [1 2 2 4], AbsTol=0);
            t.verifyEqual(value.time_stamped_data.time_stamp_value.numeric, ...
                [40 41 42 43], AbsTol=0);
            value.time_stamped_data.time_stamp_value.numeric(3) = 46;
            edited = value.physicalRecords();
            t.verifyEqual(edited(1), records(1));
            part = inspectSENSRB(edited(2).payload);
            t.verifyEqual(str2double(part.series.value(1, :)), 46, AbsTol=0);
            value.time_stamped_data = nfx.SENSRB.timeSeries('06a', 3, 48);
            t.verifyNumElements(value.physicalRecords(), 1);
        end

        function alternateNumericSpellingsAreScoped(t)
            records = splitSensor();
            records(2).payload(33:43) = uint8('+00040.0000');
            records(2).payload(106:117) = uint8('+000000002.0');
            [value, ok, status] = nfx.SENSRB.deserializeRecords(records);
            t.assertTrue(ok, status.message);
            t.verifyEqual(value.physicalRecords(), records);
            records(2).payload(33:43) = uint8('+00040.0001');
            [~, ok] = nfx.SENSRB.deserializeRecords(records);
            t.verifyFalse(ok);
        end

        function rejectNonDigitCounters(t, badCount)
            records = splitSensor();
            records(2).payload(97:98) = uint8(badCount);
            [~, ok] = nfx.SENSRB.deserializeRecords(records);
            t.verifyFalse(ok);
        end

        function alternativeAlphaNumbersPreserveValues(t)
            raw = fullSensor().payload();
            raw(304:315) = uint8('   1.0000e-8');
            raw(493:504) = uint8('  +001.00e+0');
            raw(1091:1100) = uint8('     +0.25');
            [decoded, ok, s] = nfx.SENSRB.deserialize(raw);
            t.assertTrue(ok, s.message);
            t.verifyEqual(decoded.radial_distort_1, 1e-8);
            t.verifyEqual(decoded.transform_param(1), 1);
            t.verifyEqual(decoded.uncertainty_data(1).uncertainty_value, 0.25);
            t.verifyEqual(decoded.payload(), raw);
        end

        function malformedAlphaNumbersFailCleanly(t, badTransform)
            raw = fullSensor().payload();
            raw(493:504) = uint8(badTransform);
            [value, ok, s] = nfx.SENSRB.deserialize(raw);
            t.verifyFalse(ok);
            t.verifyNotEqual(s.code, 'OK');
            t.verifyEqual(value, nfx.SENSRB());
        end

        function laterChunkNeedsItsWholeContext(t)
            records = splitSensor();
            for limit = [0 3 32 42 79 95 98 99 104 115 120 151 158]
                bad = records;
                bad(2).payload = records(2).payload(1:limit);
                [~, ok, s] = nfx.SENSRB.deserializeRecords(bad);
                t.verifyFalse(ok);
                t.verifyNotEqual(s.code, 'OK');
            end
        end

        function independentScannerFile(t)
            % Three records, 18 fragments, six series. Use literal
            % field widths so no NFX encoder supplies the expected bytes.
            types = {'06a','06b','06c','07b','07c','07d'};
            widths = [11 12 11 10 9 10];
            bases = [38 -77 600 -2 5 8];
            times = [2 1 1];
            location = ['000000000000----------------' ...
                '+00038.0000-000077.0000' '00000000600' ...
                '000000000000000000000000NNNN00'];
            first = ['Y' sprintf('%-25s', 'TEST SENSOR') repmat('-', 1, 32) ...
                sprintf('%-25s', 'TEST PLATFORM') repmat('-', 1, 32) ...
                'Airborne  0WGS84GHAESIDEG' ...
                '2026091500000000043200202609150000000004321000' ...
                '------------------NNN'];
            prefix = first;
            frames = '';
            for k = 1:3
                payload = [prefix location '06'];
                for j = 1:6
                    pair = sprintf('%012d%+0*.*f', times(k), ...
                        widths(j), 2, bases(j) + k / 10);
                    payload = [payload types{j} '0001' pair]; %#ok<AGROW>
                end
                payload = [payload '00000000']; %#ok<AGROW>
                frames = [frames sprintf('SENSRB%05d', numel(payload)) ...
                    payload]; %#ok<AGROW>
                prefix = 'NNNN';
            end
            raw = literalReaderFile();
            extra = numel(frames) + 3;
            area = sprintf('%05d000%s', extra, frames);
            raw = [raw(1:838) uint8(area) raw(end)];
            raw(364:369) = uint8(sprintf('%06d', 439 + extra));
            raw(343:354) = uint8(sprintf('%012d', numel(raw)));
            input = fullfile(t.folder, 'scanner.ntf');
            putBytes(input, raw);
            [file, ok, s] = nfx.File.read(input);
            t.assertTrue(ok, s.message);
            t.verifyFalse(file.images.pixelsLoaded);
            t.verifyEqual([file.images.tre_records.id], [1 1 1]);
            sensor = file.images.SENSRB;
            groups = sensor.time_stamped_data;
            t.verifyEqual({groups.time_stamp_type}, types);
            for j = 1:6
                t.verifyEqual(groups(j).time_stamp_time, times);
                t.verifyEqual(groups(j).time_stamp_value.numeric, ...
                    bases(j) + (1:3) / 10, AbsTol=1e-12);
            end
            output = fullfile(t.folder, 'scanner-copy.ntf');
            file.write(output, PassThrough=true);
            t.verifyEqual(readBytes(output), raw);
        end

        function readsDifferentTypesSplitBetweenInstances(t)
            records = splitSensor();
            second = uint8('0106c0001000000000002+0000000800');
            records(2).payload = [records(2).payload(1:96) second uint8('00000000')];
            [v, ok, status] = nfx.SENSRB.deserializeRecords(records);
            t.assertTrue(ok, status.message);
            t.verifyEqual({v.time_stamped_data.time_stamp_type}, {'06a','06c'});
            t.verifyEqual(v.physicalRecords(), records);
            v.time_stamped_data(1).time_stamp_value.numeric(1) = 43;
            updated = v.physicalRecords();
            t.verifyEqual(updated(2), records(2));
        end

        function rejectsEmptyContinuation(t)
            records = splitSensor();
            records(2).payload = [records(2).payload(1:96) uint8('0000000000')];
            [~, ok] = nfx.SENSRB.deserializeRecords(records);
            t.verifyFalse(ok);
        end

        function rejectUncertaintyReferencingLaterRecord(t)
            records = splitSensor();
            % Module 14 can only address samples in its own instance.
            tail = ['00001' '12d1.3     ' '-----------' '1.00000E00' '000'];
            records(1).payload = [records(1).payload(1:end-8) uint8(tail)];
            [~, ok, status] = nfx.SENSRB.deserializeRecords(records);
            t.verifyFalse(ok);
            t.verifyEqual(status.code, 'InvalidMetadata');
        end
    end
end

function records = splitSensor()
    % Hand-assemble two short physical records with one group in each.
    lead = fixtureSensor().payload();
    tail = uint8('00000000');
    first = uint8('0106a0002000000000001+40.0000000000000000002+41.0000000');
    next = uint8('0106a0002000000000002+42.0000000000000000004+43.0000000');
    records = struct('tag', 'SENSRB', 'payload', { ...
        [lead(1:end-10) first tail], ...
        [uint8('NNNN') lead(208:293) uint8('NNNN00') next tail]});
end
