classdef SensorSeriesReadTest < NfxTest
    properties (TestParameter)
        readAll = {false, true}
    end
    methods (Test)
        function sixTypesConsolidateAfterFileRead(t, readAll)
            sensor = sixSeries();
            [base, image] = fixtureFile();
            source = nfx.File(header=base.header) + ...
                (image.removeTRE(1) + sensor);
            path = fullfile(t.folder, 'series.ntf'); source.write(path);
            [file, ok, status] = nfx.File.read(path, readAll=readAll);
            t.assertTrue(ok, status.message);
            before = file.images.tre_records;
            [decoded, ok, status] = file.images.SENSRB;
            t.assertTrue(ok, status.message);
            t.verifyEqual(file.images.treCount('SENSRB'), 1);
            t.verifyGreaterThan(numel(before), 1);
            t.verifyNumElements(decoded.time_stamped_data, 6);
            verifyNumericSeries(t, decoded.time_stamped_data, sensor.time_stamped_data);
            t.verifyEqual(decoded.physicalRecords(), sensor.physicalRecords());
            t.verifyEqual(file.images.tre_records, before);
            output = fullfile(t.folder, 'copy.ntf'); file.write(output);
            t.verifyEqual(readBytes(output), readBytes(path));
        end

        function largeSingleTypePreservesNonmonotonicAndDuplicateTimes(t)
            sensor = fixtureSensor();
            time = [1:6000 5000 6002:13000];
            sensor.time_stamped_data = nfx.SENSRB.timeSeries( ...
                '07a', time, 1 + mod(1:13000, 3));
            records = sensor.physicalRecords();
            [decoded, ok, status] = nfx.SENSRB.deserializeRecords(records);
            t.assertTrue(ok, status.message);
            t.verifyNumElements(decoded.time_stamped_data, 1);
            verifyNumericSeries(t, decoded.time_stamped_data, sensor.time_stamped_data);
            t.verifyEqual(decoded.physicalRecords(), records);
        end

        function nonadjacentTextGroupsRetainRowValues(t)
            sensor = fixtureSensor();
            sensor.time_stamped_data = [ ...
                nfx.SENSRB.timeSeries('07e', [2 1], ['Y'; 'N']), ...
                nfx.SENSRB.timeSeries('10a', 1, 10), ...
                nfx.SENSRB.timeSeries('07e', [1 3], ['Y'; 'N'])];
            payload = sensor.payload();
            [decoded, ok, status] = nfx.SENSRB.deserialize(payload);
            t.assertTrue(ok, status.message);
            t.verifyEqual({decoded.time_stamped_data.time_stamp_type}, ...
                {'07e', '10a'});
            t.verifyEqual(decoded.time_stamped_data(1).time_stamp_time, ...
                [2 1 1 3], AbsTol=0);
            t.verifyEqual(decoded.time_stamped_data(1).time_stamp_value.text, ...
                ['Y'; 'N'; 'Y'; 'N']);
            t.verifyEmpty(decoded.time_stamped_data(1).time_stamp_value.numeric);
            t.verifyEqual(decoded.payload(), payload);
        end

        function uncertaintyReferencesAddressConsolidatedSamples(t)
            sensor = interleavedSensor(); payload = sensor.payload();
            [decoded, ok, status] = nfx.SENSRB.deserialize(payload);
            t.assertTrue(ok, status.message);
            t.verifyEqual({decoded.uncertainty_data.uncertainty_first_type}, ...
                {'12d1.4', '12c1.3', '06a'});
            t.verifyEqual({decoded.uncertainty_data.uncertainty_second_type}, ...
                {'12d2.1', '', ''});
            t.verifyEqual(decoded.time_stamped_data(1).time_stamp_value.numeric, ...
                [10 20 21 40], AbsTol=0);
            t.verifyTrue(decoded.validate().valid);
            t.verifyEqual(decoded.payload(), payload);
        end

        function editedMergedValueUpdatesOriginalChunkAndUncertainty(t)
            sensor = interleavedSensor(); payload = sensor.payload();
            decoded = nfx.SENSRB.deserialize(payload);
            decoded.time_stamped_data(1).time_stamp_value.numeric(4) = 41;
            edited = inspectSENSRB(decoded.payload());
            t.verifyEqual({edited.series.type}, {'10a', '10b', '10a'});
            t.verifyEqual(str2double(edited.series(3).value(2, :)), 41, AbsTol=0);
            t.verifyEqual(strtrim(edited.uncertainties(1).first), '12d3.2');
            t.verifyEqual(strtrim(edited.uncertainties(1).second), '12d2.1');
            t.verifyEqual(sensor.payload(), payload);
        end

        function uncertaintyReferencesSurvivePhysicalContinuations(t)
            sensor = interleavedSensor();
            sensor.time_stamped_data(3) = nfx.SENSRB.timeSeries( ...
                '10a', 1:6000, 101:6100);
            records = sensor.physicalRecords();
            [decoded, ok, status] = nfx.SENSRB.deserializeRecords(records);
            t.assertTrue(ok, status.message);
            t.verifyGreaterThan(numel(records), 1);
            t.verifyEqual(decoded.uncertainty_data(1).uncertainty_first_type, '12d1.4');
            t.verifyEqual(decoded.time_stamped_data(1).time_stamp_value.numeric(4), ...
                102, AbsTol=0);
            t.verifyEqual(decoded.physicalRecords(), records);
            decoded.time_stamped_data(1).time_stamp_value.numeric(4) = 999;
            [again, ok, status] = ...
                nfx.SENSRB.deserializeRecords(decoded.physicalRecords());
            t.assertTrue(ok, status.message);
            t.verifyEqual(again.time_stamped_data(1).time_stamp_value.numeric(4), ...
                999, AbsTol=0);
            t.verifyEqual(again.uncertainty_data, decoded.uncertainty_data);
        end

        function resizedSeriesUsesNewPackingAndPreservesReferences(t)
            decoded = nfx.SENSRB.deserialize(interleavedSensor().payload());
            decoded.time_stamped_data(1) = nfx.SENSRB.timeSeries( ...
                '10a', [1 2 2 4 5], [10 20 21 40 50]);
            payload = decoded.payload(); parsed = inspectSENSRB(payload);
            t.verifyNumElements(parsed.series, 2);
            t.verifyEqual(strtrim(parsed.uncertainties(1).first), '12d1.4');
            [again, ok, status] = nfx.SENSRB.deserialize(payload);
            t.assertTrue(ok, status.message);
            verifyNumericSeries(t, again.time_stamped_data, decoded.time_stamped_data);
        end

        function typeChangeInvalidatesImportedLayout(t)
            decoded = nfx.SENSRB.deserialize(interleavedSensor().payload());
            decoded.time_stamped_data(2).time_stamp_type = '10c';
            [again, ok, status] = nfx.SENSRB.deserialize(decoded.payload());
            t.assertTrue(ok, status.message);
            t.verifyEqual({again.time_stamped_data.time_stamp_type}, {'10a', '10c'});
            t.verifyEqual(again.time_stamped_data, decoded.time_stamped_data, AbsTol=0);
        end

        function shortenedSeriesChecksRemovedUncertaintyTarget(t)
            decoded = nfx.SENSRB.deserialize(interleavedSensor().payload());
            decoded.time_stamped_data(1) = nfx.SENSRB.timeSeries( ...
                '10a', [1 2 2], [10 20 21]);
            report = decoded.validate();
            t.verifyFalse(report.valid);
            t.verifyTrue(any(strcmp({report.issues.id}, 'UncertaintyIndex')));
            % The first uncertainty referred to the deleted fourth sample.
            decoded.uncertainty_data(1) = [];
            payload = decoded.payload();
            parsed = inspectSENSRB(payload);
            t.verifyEqual({parsed.series.type}, {'10a', '10b'});
            t.verifyEqual(strtrim(parsed.uncertainties(1).first), '12c1.3');
            [again, ok, status] = nfx.SENSRB.deserialize(payload);
            t.assertTrue(ok, status.message);
            verifyNumericSeries(t, again.time_stamped_data, decoded.time_stamped_data);
        end

        function typeReorderingInvalidatesImportedLayout(t)
            decoded = nfx.SENSRB.deserialize(interleavedSensor().payload());
            decoded.uncertainty_data = decoded.uncertainty_data([]);
            decoded.time_stamped_data = decoded.time_stamped_data([2 1]);
            [again, ok, status] = nfx.SENSRB.deserialize(decoded.payload());
            t.assertTrue(ok, status.message);
            t.verifyEqual({again.time_stamped_data.time_stamp_type}, {'10b', '10a'});
            t.verifyEqual(again.time_stamped_data, decoded.time_stamped_data, AbsTol=0);
        end

        function newlyAddedDuplicateTypeIsNotDropped(t)
            decoded = nfx.SENSRB.deserialize(interleavedSensor().payload());
            decoded.time_stamped_data(3) = nfx.SENSRB.timeSeries('10a', 6, 60);
            [again, ok, status] = nfx.SENSRB.deserialize(decoded.payload());
            t.assertTrue(ok, status.message);
            t.verifyNumElements(again.time_stamped_data, 2);
            t.verifyEqual(again.time_stamped_data(1).time_stamp_time, ...
                [1 2 2 4 6], AbsTol=0);
            t.verifyEqual(again.time_stamped_data(1).time_stamp_value.numeric, ...
                [10 20 21 40 60], AbsTol=0);
        end

        function removedSeriesDoesNotReuseStaleLayout(t)
            decoded = nfx.SENSRB.deserialize(interleavedSensor().payload());
            decoded.uncertainty_data = decoded.uncertainty_data([]);
            decoded.time_stamped_data = decoded.time_stamped_data([]);
            [again, ok, status] = nfx.SENSRB.deserialize(decoded.payload());
            t.assertTrue(ok, status.message);
            t.verifyEmpty(again.time_stamped_data);
        end

        function outerCounterChunksReencodeExactly(t)
            sensor = manyGroups(); records = sensor.physicalRecords();
            [decoded, ok, status] = nfx.SENSRB.deserializeRecords(records);
            t.assertTrue(ok, status.message);
            t.verifyNumElements(records, 2);
            t.verifyNumElements(decoded.time_stamped_data, 1);
            t.verifyEqual(decoded.time_stamped_data.time_stamp_time, 1:101, AbsTol=0);
            t.verifyEqual(decoded.physicalRecords(), records);
        end

        function continuationHasOnlyReferenceAndOverflow(t)
            records = manyGroups().physicalRecords();
            t.assertNumElements(records, 2);
            % Modules 1-4 absent, 5-6 repeated, 7-11 absent, then two
            % complete 10a groups in module 12 and no modules 13-15.
            expected = ['NNNN000000000000----------------' ...
                '+40.0000000-105.000000000000001000' repmat('0', 1, 24) ...
                'NNNN000210a0001000000000100000000100' ...
                '10a0001000000000101000000101' '00000000'];
            t.verifyEqual(records(2).payload, uint8(expected));
        end

        function malformedAttachmentReturnsNoPartialSeries(t)
            records = manyGroups().physicalRecords();
            for invalid = {[], struct(), records([]), records.', ...
                    rmfield(records, 'payload')}
                rejectGroup(t, invalid{1}, 'InvalidPayload');
            end
            bad = records;
            bad(2).tag = 'RPC00B';
            rejectGroup(t, bad, 'InvalidPayload');
            bad(2).tag = "SENSRB";
            rejectGroup(t, bad, 'InvalidPayload');
            bad = records;
            bad(1).payload = uint8('Y');
            rejectGroup(t, bad, 'TruncatedPayload');
            bad = records;
            bad(2).payload = bad(2).payload(1:end-1);
            rejectGroup(t, bad, 'TruncatedPayload');
            rejectGroup(t, [records(1) records(1)], 'MissingContext');
            % A syntactically valid continuation cannot be appended to a
            % short first record whose samples fit in one instance.
            rejectGroup(t, [fixtureSensor().physicalRecords() records(2)], ...
                'InvalidContinuation');
        end

        function invalidSensorMetadataAndContext(t)
            records = manyGroups().physicalRecords();
            bad = records;
            bad(1).payload(2:26) = uint8(blanks(25));
            rejectGroup(t, bad, 'InvalidMetadata');
            bad = records;
            bad(2).payload(34) = uint8('3');
            rejectGroup(t, bad, 'NoncanonicalPayload');
            bad = records;
            bad(2).payload(99:101) = uint8('99x');
            rejectGroup(t, bad, 'InvalidField');
        end

        function exponentialRoundingAcrossOneIsStable(t)
            sensor = fullSensor();
            sensor.transform_param(1:2) = [0.99999999 -0.9999999];
            sensor.uncertainty_data = [ ...
                nfx.SENSRB.uncertainty('06a', 0.999999), ...
                nfx.SENSRB.uncertainty('06a', -0.99999, '06b')];
            payload = sensor.payload();
            out = inspectSENSRB(payload);
            t.verifyEqual({out.uncertainties.literal}, {'1.00000E00', '-1.0000E00'});
            t.verifyEqual(out.fields.i04l, '1.0000000E00');
            t.verifyEqual(out.fields.i04m, '-1.000000E00');
            [copy, ok, status] = nfx.SENSRB.deserialize(payload);
            t.assertTrue(ok, status.message);
            t.verifyEqual(copy.payload(), payload);
            t.verifyEqual(copy.transform_param(1:2), [1 -1]);
        end

        function twoDigitExponentLimits(t)
            for polarity = [-1 1]
                sensor = fullSensor();
                sensor.transform_param(1) = polarity * 1e-99;
                sensor.uncertainty_data = ...
                    nfx.SENSRB.uncertainty('06a', polarity * 1e-99, '06b');
                payload = sensor.payload();
                [copy, ok, status] = nfx.SENSRB.deserialize(payload);
                t.assertTrue(ok, status.message);
                t.verifyEqual(copy.payload(), payload);
                t.verifyEqual(copy.transform_param(1), polarity * 1e-99);
                t.verifyEqual(copy.uncertainty_data.uncertainty_value, polarity * 1e-99);

                % Reducing precision to a single digit would mask E-100.
                outside = polarity * 9.6e-100;
                sensor.uncertainty_data = nfx.SENSRB.uncertainty('06a', outside, '06b');
                t.verifyFalse(sensor.validate().valid);
                sensor.uncertainty_data = nfx.SENSRB.uncertainty('06a', 0.5);
                sensor.transform_param(1) = outside;
                t.verifyFalse(sensor.validate().valid);
                sensor.transform_param(1) = 1;
                sensor.radial_distort_1 = outside;
                t.verifyFalse(sensor.validate().valid);
            end
        end

        function orientationMustSurviveFieldRounding(t)
            % These values satisfy the tolerance as supplied, but exceed
            % it when read back from ten-byte BCS-N fields.
            sensor = fullSensor();
            q = -0.500000249;
            t.assertLessThan(abs(4 * q^2 - 1), 1e-6);
            sensor.attitude_q1 = q; sensor.attitude_q2 = q;
            sensor.attitude_q3 = q; sensor.attitude_q4 = q;
            report = sensor.validate();
            t.verifyTrue(any(strcmp({report.issues.id}, 'QuaternionNorm')));
            t.verifyError(@() sensor.payload(), 'nfx:Invalid');

            sensor = fullSensor();
            x = 0.9999997114;
            t.assertLessThan(sqrt(3) * (1 - x^2), 1e-6);
            sensor.icx_north_or_x = -x;
            sensor.icy_east_or_y = -x;
            sensor.icz_down_or_z = x;
            report = sensor.validate();
            t.verifyTrue(any(strcmp({report.issues.id}, 'AttitudeBasis')));
            t.verifyError(@() sensor.payload(), 'nfx:Invalid');

            sensor.icx_north_or_x = -1;
            sensor.icy_east_or_y = -1;
            sensor.icz_down_or_z = 1;
            raw = sensor.payload();
            [copy, ok, status] = nfx.SENSRB.deserialize(raw);
            t.assertTrue(ok, status.message);
            t.verifyEqual(copy.payload(), raw);
        end

        function malformedTransformAndPixelTypes(t)
            records = fullSensor().physicalRecords();
            % Modules 1 through 4 precede TRANSFORM_PARAMS at byte 492.
            t.assertEqual(records.payload(492), uint8('6'));
            for count = '137'
                bad = records;
                bad.payload(492) = uint8(count);
                rejectGroup(t, bad, 'InvalidCount');
            end
            % One pixel-reference set of type 10a with two samples.
            pos = strfind(char(records.payload), '0110a0002');
            t.assertNumElements(pos, 1);
            records.payload(pos+2:pos+4) = uint8('99x');
            rejectGroup(t, records, 'InvalidField');
        end

        function distinctAttachmentsAreNeverMerged(t)
            first = manyGroups(); second = first;
            second.sensor = 'SECOND SENSOR';
            [~, image] = fixtureFile(); image = image.removeTRE(1) + first + second;
            a = image.SENSRB(1); b = image.SENSRB(2);
            t.verifyEqual(image.treCount('SENSRB'), 2);
            t.verifyEqual(a.sensor, first.sensor);
            t.verifyEqual(b.sensor, second.sensor);
            t.verifyNumElements(a.time_stamped_data, 1);
            t.verifyNumElements(b.time_stamped_data, 1);
            t.verifyEqual(a.physicalRecords(), first.physicalRecords());
            t.verifyEqual(b.physicalRecords(), second.physicalRecords());
        end
    end
end

function rejectGroup(t, records, reason)
    [decoded, ok, status] = nfx.SENSRB.deserializeRecords(records);
    t.verifyFalse(ok);
    t.verifyEqual(status.code, reason);
    t.verifyEqual(decoded, nfx.SENSRB());
end

function sensor = sixSeries()
    sensor = fixtureSensor();
    types = {'06a', '06b', '06c', '07b', '07c', '07d'};
    bases = [40 -105 1000 10 20 30];
    time = 1:5000; time(3333) = time(3332);
    for k = 1:numel(types)
        sensor.time_stamped_data(k) = nfx.SENSRB.timeSeries( ...
            types{k}, time, bases(k) + mod(1:numel(time), 2));
    end
end

function sensor = interleavedSensor()
    sensor = fixtureSensor();
    sensor.time_stamped_data = [ ...
        nfx.SENSRB.timeSeries('10a', [1 2], [10 20]), ...
        nfx.SENSRB.timeSeries('10b', 3, 30), ...
        nfx.SENSRB.timeSeries('10a', [2 4], [21 40])];
    sensor.uncertainty_data = [ ...
        nfx.SENSRB.uncertainty('12d3.2', 0.1, '12d2.1'), ...
        nfx.SENSRB.uncertainty('12c3.1', 0.5), ...
        nfx.SENSRB.uncertainty('06a', 0.25)];
end

function sensor = manyGroups()
    sensor = fixtureSensor();
    for k = 1:101
        sensor.time_stamped_data(k) = nfx.SENSRB.timeSeries('10a', k, k);
    end
end

function verifyNumericSeries(t, actual, expected)
    t.verifyEqual({actual.time_stamp_type}, {expected.time_stamp_type});
    t.verifyEqual({actual.time_stamp_time}, {expected.time_stamp_time}, AbsTol=0);
    a = [actual.time_stamp_value]; b = [expected.time_stamp_value];
    t.verifyEqual({a.numeric}, {b.numeric}, AbsTol=0);
    % Numeric samples have no text values; unused empty widths can differ.
    t.verifyTrue(all(cellfun(@isempty, {a.text})));
end
