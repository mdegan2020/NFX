classdef PublicApiTest < NfxTest
    %PublicApiTest - Minimum supported entry points of the 1.x API
    %   Permit additional classes, operations, properties and trailing outputs.
    methods (Test)
        function concreteMetadata(t)
            tags = [ ...
                "ACCHZB" "ACCPOB" "ACCVTB" "ACFTB"  "AIMIDB" "ASTORA" "ATTPTA"
                "BANDSB" "BCHIPA" "BLOCKA" "BNDPLB" "BNDPLC" "CAMSDA" "CCINFA"
                "COMNTA" "CONTXA" "CSCCGA" "CSCRNA" "CSDIDA" "CSEPHA" "CSEXRA"
                "CSEXRB" "CSPROA" "CSRLSB" "CSSFAA" "CSWRPB" "ENGRDA" "EXOPTA"
                "EXPLTB" "FACCBB" "FASYWA" "FCRNSA" "FREESA" "FSYNWA" "GEOLOB"
                "GEOPSB" "GRDPSB" "HISTOA" "ICHIPB" "ILLUMB" "IOMAPA" "ISACPA"
                "ISASIA" "ISATPA" "J2KLRA" "J2KLRB" "MAPLOB" "MATESA" "MENSRB"
                "MICIDA" "MIMCSA" "MITOCA" "MSTGTA" "MTIMFA" "MTIMSA" "MTIRPB"
                "NBLOCA" "PATCHB" "PIAEQA" "PIAEVA" "PIAIMC" "PIAPEB" "PIAPRD"
                "PIATGB" "PIXMTA" "PIXQLA" "PRJPSB" "REGPTB" "REGPTC" "RELCCA"
                "RPC00B" "RSMAPA" "RSMAPB" "RSMDCA" "RSMDCB" "RSMECA" "RSMECB"
                "RSMGGA" "RSMGIA" "RSMIDA" "RSMPCA" "RSMPIA" "S2EVPA" "SECTGA"
                "SECURA" "SENSRB" "SNSPSB" "SOURCB" "STDIDC" "STREOB" "SYSIDA"];
            verifyMetadata(t, [tags(:)' "TMINTA" "USE00A" "XMLDCA"], ...
                ?nfx.TRE, ["bytes" "physicalRecords"]);
            verifyMetadata(t, ["CSATTB" "CSCSDB" "CSEPHB" "CSSFAB"], ...
                ?nfx.SensorDES, ["segment" "subheader"]);
        end

        function publicTypes(t)
            names = [ ...
                "CalibrationErrorGroup" "CollectionCriterion" "CorrelationPairing" ...
                "DESHeader" "DESSegment" "EarthOrientation" "ExploitationInfo" ...
                "FiducialTransform" "FieldAlignmentGrid" "File" "FileHeader" ...
                "GLASCorrelation" "HistoryEvent" "ImageHeader" "ImageSegment" ...
                "ImagingOperation" "InteriorOrientation" "JPEG2000" ...
                "LosslessJPEG" "MIECollection" "MotionBlock" "QualityMetric" ...
                "RSMCorrelation" "RSMParameters" "SensorBand" "SensorErrorCore" ...
                "SensorErrorGroup" "SPDCF" "SpectralBand" "TelescopeOptics" ...
                "TextHeader" "TextSegment" "TimeSyncError" "TRERecord" ...
                "UnmodeledErrorGrid" "WarpingSet"];
            verifyClasses(t, names);
            t.verifyEqual(nargin(@nfx.snipCitation), 2);
            t.verifyEqual(nargout(@nfx.snipCitation), 1);
            t.verifyEqual(nargin(@nfx.version), 0);
            t.verifyEqual(nargout(@nfx.version), 2);
        end

        function filesAndSegments(t)
            verifyCalls(t, ?nfx.File, "read", 3, true);
            verifyCalls(t, ?nfx.File, ["readAll" "readSegment" "indexImages"], 3);
            verifyCalls(t, ?nfx.File, "replaceImage", 1);
            verifyCalls(t, ?nfx.File, "effectiveTREs", 2);
            verifyCalls(t, ?nfx.File, "write", 0);
            verifyFields(t, ?nfx.File, ["images" "texts" "des" "context_complete"]);
            verifyCalls(t, ?nfx.ImageSegment, ["read" "index" "readRegion"], 3);
            verifyCalls(t, ?nfx.ImageSegment, ["uncompress" "compress" "padMask"], 1);
            verifyCalls(t, ?nfx.ImageSegment, ["SENSRB" "RPC00B" "ENGRDA"], 3);
            verifyFields(t, ?nfx.ImageSegment, ["data" "header"], true);
            verifyFields(t, ?nfx.ImageSegment, ["isIndexed" "pixelsLoaded" ...
                "compression" "li" "lish" "number_bands" "number_frames"]);
            verifyAttachments(t, [?nfx.File ?nfx.ImageSegment ?nfx.TextSegment]);
            verifyFields(t, ?nfx.TRERecord, ...
                ["id" "tag" "records" "physical_count" "byte_count"]);
            verifyCalls(t, ?nfx.MIECollection, "read", 3, true);
            verifyCalls(t, ?nfx.MIECollection, "readBlock", 3);
            verifyCalls(t, ?nfx.MIECollection, ["plus" "plan" "validate" "write"], 1);
            verifyCalls(t, ?nfx.JPEG2000, ["decode" "inspect"], 1, true);
        end

        function sensorGroups(t)
            verifyCalls(t, ?nfx.SENSRB, "deserializeRecords", 3, true);
            verifyCalls(t, ?nfx.SENSRB, ["pointSet" "timeSeries" "pixelSeries" ...
                "uncertainty" "additionalParameter"], 1, true);
            verifyFields(t, ?nfx.SENSRB, ["point_data" "time_stamped_data" ...
                "pixel_referenced_data" "uncertainty_data" "additional_parameter_data"], true);
        end
    end
end

function verifyClasses(t, names)
    for name = names
        cls = meta.class.fromName(char("nfx." + name));
        t.assertNotEmpty(cls, name);
        t.verifyFalse(cls.Hidden || cls.Abstract, name);
    end
end

function verifyMetadata(t, names, base, methods)
    verifyClasses(t, names);
    t.verifyFalse(base.Hidden);
    for name = names
        cls = meta.class.fromName(char("nfx." + name));
        t.verifyTrue(cls < base, name);
        verifyCalls(t, cls, "deserialize", 3, true);
        verifyCalls(t, cls, ["validate" "payload" methods], 1);
    end
end

function verifyAttachments(t, classes)
    for cls = classes
        verifyCalls(t, cls, ["tre" "treCount"], 3);
        verifyCalls(t, cls, ["plus" "removeTRE" "validate"], 1);
        verifyFields(t, cls, ["tre_ids" "tre_tags" "tre_records"]);
    end
end

function verifyCalls(t, cls, names, outputs, isStatic)
    if nargin < 5, isStatic = false; end
    items = cls.MethodList;
    available = arrayfun(@(m) ~m.Hidden && isequal(m.Access, 'public') && ...
        m.Static == isStatic && numel(m.OutputNames) >= outputs, items);
    missing = setdiff(names, string({items(available).Name}));
    t.verifyEmpty(missing, cls.Name);
end

function verifyFields(t, cls, names, writable)
    if nargin < 4, writable = false; end
    items = cls.PropertyList;
    available = arrayfun(@(p) ~p.Hidden && isequal(p.GetAccess, 'public') && ...
        (~writable || (isequal(p.SetAccess, 'public') && ~p.Constant)), items);
    missing = setdiff(names, string({items(available).Name}));
    t.verifyEmpty(missing, cls.Name);
end
