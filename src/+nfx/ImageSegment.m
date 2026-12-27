classdef ImageSegment
    %ImageSegment - Image pixels, header, and ordered TRE snapshots
    %   OBJ = ImageSegment creates an empty segment for incremental editing.
    %
    %   OBJ = ImageSegment(DATA) attaches dense real uint8 or uint16 pixels
    %   in rows-by-columns-by-bands-by-frames order without converting class.
    %   Multiple frames require matching MTIMSA timing and a motion ICAT.
    %
    %   OBJ = ImageSegment(DATA,header=HEADER) also supplies image metadata.
    %   Derived fields always reflect DATA and current block dimensions.
    %
    %   ImageSegment functions:
    %       plus      - Append a validated TRE snapshot
    %       removeTRE - Remove one attachment by its ID
    %       validate  - Check header, data, and attached TREs
    %       compress  - Capture an experimental lossless OpenJPEG encoding
    %       uncompress - Restore native uncompressed storage
    %       read      - Return a value retaining deferred source pixels
    %       index     - Build a reusable directory for deferred regions
    %       readRegion - Return a chip or a JPEG2000 resolution level
    %       padMask   - Identify omitted and padded pixels of an M5 image
    %
    %   ImageSegment properties:
    %       data     - Native pixels; deferred access loads a temporary copy
    %       pixelsLoaded - True when pixels are retained in this value
    %       isIndexed - True when this deferred value has been indexed
    %       header   - Editable image header with derived dimensions
    %       tre_ids  - Attachment IDs in insertion order
    %       tre_tags - Six-character tags in insertion order
    %       lish     - Derived subheader byte length
    %       li       - Derived stored image byte length
    %       tre_records - Physical snapshots, including derived records
    %       number_frames - Frame count in the native pixel array
    %       compression - Retained JPEG2000 or LosslessJPEG snapshot, or empty
    %
    %   See also ImageHeader, RPC00B, File

    properties (Dependent)
        data % Native rows-by-columns-by-bands-by-frames pixels
        header % Metadata with fresh derived fields
    end
    properties (Dependent, SetAccess = private)
        tre_ids % Ordered private-collection identities, exposed for removal
        tre_tags % Ordered tags, one row per attachment
        tre_records % Physical record snapshots, including logical attachment IDs
        lish % Serialized image header length
        li % Serialized padded pixel or compressed codestream length
        number_frames % Frame count derived from the fourth pixel dimension
        compression % Immutable encoding snapshot, empty for NC or deferred pixels
        pixelsLoaded % True when native pixels are retained in this value
        isIndexed % True after explicit preparation of a deferred image
        number_bands % Band count available without reading pixels
    end
    properties (Access = private)
        pixels = zeros(0, 0, 'uint8')
        headerValue
        store
        stats = struct('bits', 1, 'trailing', 8)
        compressed
        lossless = nfx.LosslessJPEG.empty(1, 0)
        source = nfx.internal.emptyImageSource()
    end
    methods (Static, Access = ?nfx.internal.FileReader)
        function [obj, ok, status] = restoreDeferred(source, store)
            %restoreDeferred - Preserve source metadata without pixel I/O
            obj = nfx.ImageSegment(header=source.entry.header);
            if source.entry.layout.nbpp > 8
                obj.pixels = zeros(0, 0, 'uint16');
            end
            obj.source = source;
            obj.store = store;
            records = store.records;
            selected = find(strcmp({records.tag}, 'J2KLRA'));
            compressedSource = strcmp(source.entry.layout.ic, 'C8');
            validLayers = (compressedSource && isscalar(selected)) || ...
                (~compressedSource && isempty(selected));
            if ~validLayers
                ok = false; status = nfx.internal.readStatus();
                status.code = 'MalformedFile';
                status.message = 'Only C8 imagery requires one original J2KLRA.';
                return
            end
            if compressedSource
                obj.source.j2klra = records(selected).payload;
                % These checks depend only on the headers and declared
                % length. Leave the actual codestream deferred.
                [~, ok, status] = readJPEG2000Profile(source.entry, ...
                    obj.source.j2klra, source.entry.location.dataLength);
                if ~ok, return; end
                obj.store = obj.store.withoutJPEG2000();
            end
            report = obj.validateStructure(); ok = report.valid;
            status = nfx.internal.readStatus(); status.pixels_complete = false;
            if ~ok
                status.code = 'MalformedFile';
                status.message = report.issues(1).message;
            end
        end

        function [obj, ok, status] = restoreRead(data, header, store, compression, jpeg) %#codegen
            %restoreRead - Recheck geometry and snapshots after pixel decoding
            obj = nfx.ImageSegment(data, header=header);
            obj.store = store;
            if ~isempty(compression), obj.store = obj.store.withoutJPEG2000(); end
            obj.compressed = compression;
            obj.lossless = jpeg;
            report = obj.validateStructure(); ok = report.valid;
            status = nfx.internal.readStatus();
            if ~ok
                obj = nfx.ImageSegment(); status.code = 'MalformedFile';
                status.message = report.issues(1).message;
            end
        end
    end
    methods
        function [tre, ok, status] = GEOPSB(obj, index, options) %#codegen
            %GEOPSB - Retrieve an independent editable GEOPSB value
            %   [TRE, OK, STATUS] = OBJ.GEOPSB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar GEOPSB and OK=false.
            %
            %   See also nfx.GEOPSB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.GEOPSB(), index, options.ID);
        end

        function [tre, ok, status] = BNDPLC(obj, index, options) %#codegen
            %BNDPLC - Retrieve an independent editable BNDPLC value
            %   [TRE, OK, STATUS] = OBJ.BNDPLC(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar BNDPLC and OK=false.
            %
            %   See also nfx.BNDPLC.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.BNDPLC(), index, options.ID);
        end

        function [tre, ok, status] = XMLDCA(obj, index, options) %#codegen
            %XMLDCA - Retrieve an independent editable XMLDCA value
            %   [TRE, OK, STATUS] = OBJ.XMLDCA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar XMLDCA and OK=false.
            %
            %   See also nfx.XMLDCA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.XMLDCA(), index, options.ID);
        end

        function [tre, ok, status] = SECURA(obj, index, options) %#codegen
            %SECURA - Retrieve an independent editable SECURA value
            %   [TRE, OK, STATUS] = OBJ.SECURA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar SECURA and OK=false.
            %
            %   See also nfx.SECURA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.SECURA(), index, options.ID);
        end

        function [tre, ok, status] = PIXQLA(obj, index, options) %#codegen
            %PIXQLA - Retrieve an independent editable PIXQLA value
            %   [TRE, OK, STATUS] = OBJ.PIXQLA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar PIXQLA and OK=false.
            %
            %   See also nfx.PIXQLA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.PIXQLA(), index, options.ID);
        end

        function [tre, ok, status] = CSCCGA(obj, index, options) %#codegen
            %CSCCGA - Retrieve an independent editable CSCCGA value
            %   [TRE, OK, STATUS] = OBJ.CSCCGA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar CSCCGA and OK=false.
            %
            %   See also nfx.CSCCGA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CSCCGA(), index, options.ID);
        end

        function [tre, ok, status] = MSTGTA(obj, index, options) %#codegen
            %MSTGTA - Retrieve an independent editable MSTGTA value
            %   [TRE, OK, STATUS] = OBJ.MSTGTA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar MSTGTA and OK=false.
            %
            %   See also nfx.MSTGTA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.MSTGTA(), index, options.ID);
        end

        function [tre, ok, status] = BLOCKA(obj, index, options) %#codegen
            %BLOCKA - Retrieve an independent editable BLOCKA value
            %   [TRE, OK, STATUS] = OBJ.BLOCKA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar BLOCKA and OK=false.
            %
            %   See also nfx.BLOCKA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.BLOCKA(), index, options.ID);
        end

        % BEGIN published TRE accessors
        function [tre, ok, status] = ACCHZB(obj, index, options) %#codegen
            %ACCHZB - Retrieve an independent editable ACCHZB value
            %   [TRE, OK, STATUS] = OBJ.ACCHZB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar ACCHZB and OK=false.
            %
            %   See also nfx.ACCHZB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ACCHZB(), index, options.ID);
        end

        function [tre, ok, status] = ACCPOB(obj, index, options) %#codegen
            %ACCPOB - Retrieve an independent editable ACCPOB value
            %   [TRE, OK, STATUS] = OBJ.ACCPOB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar ACCPOB and OK=false.
            %
            %   See also nfx.ACCPOB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ACCPOB(), index, options.ID);
        end

        function [tre, ok, status] = ACCVTB(obj, index, options) %#codegen
            %ACCVTB - Retrieve an independent editable ACCVTB value
            %   [TRE, OK, STATUS] = OBJ.ACCVTB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar ACCVTB and OK=false.
            %
            %   See also nfx.ACCVTB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ACCVTB(), index, options.ID);
        end

        function [tre, ok, status] = ASTORA(obj, index, options) %#codegen
            %ASTORA - Retrieve an independent editable ASTORA value
            %   [TRE, OK, STATUS] = OBJ.ASTORA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar ASTORA and OK=false.
            %
            %   See also nfx.ASTORA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ASTORA(), index, options.ID);
        end

        function [tre, ok, status] = ATTPTA(obj, index, options) %#codegen
            %ATTPTA - Retrieve an independent editable ATTPTA value
            %   [TRE, OK, STATUS] = OBJ.ATTPTA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar ATTPTA and OK=false.
            %
            %   See also nfx.ATTPTA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ATTPTA(), index, options.ID);
        end

        function [tre, ok, status] = BCHIPA(obj, index, options) %#codegen
            %BCHIPA - Retrieve an independent editable BCHIPA value
            %   [TRE, OK, STATUS] = OBJ.BCHIPA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar BCHIPA and OK=false.
            %
            %   See also nfx.BCHIPA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.BCHIPA(), index, options.ID);
        end

        function [tre, ok, status] = BNDPLB(obj, index, options) %#codegen
            %BNDPLB - Retrieve an independent editable BNDPLB value
            %   [TRE, OK, STATUS] = OBJ.BNDPLB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar BNDPLB and OK=false.
            %
            %   See also nfx.BNDPLB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.BNDPLB(), index, options.ID);
        end

        function [tre, ok, status] = CCINFA(obj, index, options) %#codegen
            %CCINFA - Retrieve an independent editable CCINFA value
            %   [TRE, OK, STATUS] = OBJ.CCINFA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar CCINFA and OK=false.
            %
            %   See also nfx.CCINFA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CCINFA(), index, options.ID);
        end

        function [tre, ok, status] = COMNTA(obj, index, options) %#codegen
            %COMNTA - Retrieve an independent editable COMNTA value
            %   [TRE, OK, STATUS] = OBJ.COMNTA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar COMNTA and OK=false.
            %
            %   See also nfx.COMNTA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.COMNTA(), index, options.ID);
        end

        function [tre, ok, status] = CSEPHA(obj, index, options) %#codegen
            %CSEPHA - Retrieve an independent editable CSEPHA value
            %   [TRE, OK, STATUS] = OBJ.CSEPHA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar CSEPHA and OK=false.
            %
            %   See also nfx.CSEPHA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CSEPHA(), index, options.ID);
        end

        function [tre, ok, status] = CSEXRA(obj, index, options) %#codegen
            %CSEXRA - Retrieve an independent editable CSEXRA value
            %   [TRE, OK, STATUS] = OBJ.CSEXRA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar CSEXRA and OK=false.
            %
            %   See also nfx.CSEXRA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CSEXRA(), index, options.ID);
        end

        function [tre, ok, status] = CSPROA(obj, index, options) %#codegen
            %CSPROA - Retrieve an independent editable CSPROA value
            %   [TRE, OK, STATUS] = OBJ.CSPROA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar CSPROA and OK=false.
            %
            %   See also nfx.CSPROA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CSPROA(), index, options.ID);
        end

        function [tre, ok, status] = CSSFAA(obj, index, options) %#codegen
            %CSSFAA - Retrieve an independent editable CSSFAA value
            %   [TRE, OK, STATUS] = OBJ.CSSFAA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar CSSFAA and OK=false.
            %
            %   See also nfx.CSSFAA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CSSFAA(), index, options.ID);
        end

        function [tre, ok, status] = EXOPTA(obj, index, options) %#codegen
            %EXOPTA - Retrieve an independent editable EXOPTA value
            %   [TRE, OK, STATUS] = OBJ.EXOPTA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar EXOPTA and OK=false.
            %
            %   See also nfx.EXOPTA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.EXOPTA(), index, options.ID);
        end

        function [tre, ok, status] = EXPLTB(obj, index, options) %#codegen
            %EXPLTB - Retrieve an independent editable EXPLTB value
            %   [TRE, OK, STATUS] = OBJ.EXPLTB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar EXPLTB and OK=false.
            %
            %   See also nfx.EXPLTB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.EXPLTB(), index, options.ID);
        end

        function [tre, ok, status] = FACCBB(obj, index, options) %#codegen
            %FACCBB - Retrieve an independent editable FACCBB value
            %   [TRE, OK, STATUS] = OBJ.FACCBB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar FACCBB and OK=false.
            %
            %   See also nfx.FACCBB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.FACCBB(), index, options.ID);
        end

        function [tre, ok, status] = GEOLOB(obj, index, options) %#codegen
            %GEOLOB - Retrieve an independent editable GEOLOB value
            %   [TRE, OK, STATUS] = OBJ.GEOLOB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar GEOLOB and OK=false.
            %
            %   See also nfx.GEOLOB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.GEOLOB(), index, options.ID);
        end

        function [tre, ok, status] = GRDPSB(obj, index, options) %#codegen
            %GRDPSB - Retrieve an independent editable GRDPSB value
            %   [TRE, OK, STATUS] = OBJ.GRDPSB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar GRDPSB and OK=false.
            %
            %   See also nfx.GRDPSB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.GRDPSB(), index, options.ID);
        end

        function [tre, ok, status] = IOMAPA(obj, index, options) %#codegen
            %IOMAPA - Retrieve an independent editable IOMAPA value
            %   [TRE, OK, STATUS] = OBJ.IOMAPA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar IOMAPA and OK=false.
            %
            %   See also nfx.IOMAPA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.IOMAPA(), index, options.ID);
        end

        function [tre, ok, status] = ISACPA(obj, index, options) %#codegen
            %ISACPA - Retrieve an independent editable ISACPA value
            %   [TRE, OK, STATUS] = OBJ.ISACPA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar ISACPA and OK=false.
            %
            %   See also nfx.ISACPA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ISACPA(), index, options.ID);
        end

        function [tre, ok, status] = ISASIA(obj, index, options) %#codegen
            %ISASIA - Retrieve an independent editable ISASIA value
            %   [TRE, OK, STATUS] = OBJ.ISASIA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar ISASIA and OK=false.
            %
            %   See also nfx.ISASIA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ISASIA(), index, options.ID);
        end

        function [tre, ok, status] = ISATPA(obj, index, options) %#codegen
            %ISATPA - Retrieve an independent editable ISATPA value
            %   [TRE, OK, STATUS] = OBJ.ISATPA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar ISATPA and OK=false.
            %
            %   See also nfx.ISATPA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ISATPA(), index, options.ID);
        end

        function [tre, ok, status] = J2KLRB(obj, index, options) %#codegen
            %J2KLRB - Retrieve an independent editable J2KLRB value
            %   [TRE, OK, STATUS] = OBJ.J2KLRB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar J2KLRB and OK=false.
            %
            %   See also nfx.J2KLRB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.J2KLRB(), index, options.ID);
        end

        function [tre, ok, status] = MAPLOB(obj, index, options) %#codegen
            %MAPLOB - Retrieve an independent editable MAPLOB value
            %   [TRE, OK, STATUS] = OBJ.MAPLOB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar MAPLOB and OK=false.
            %
            %   See also nfx.MAPLOB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.MAPLOB(), index, options.ID);
        end

        function [tre, ok, status] = MENSRB(obj, index, options) %#codegen
            %MENSRB - Retrieve an independent editable MENSRB value
            %   [TRE, OK, STATUS] = OBJ.MENSRB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar MENSRB and OK=false.
            %
            %   See also nfx.MENSRB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.MENSRB(), index, options.ID);
        end

        function [tre, ok, status] = MTIRPB(obj, index, options) %#codegen
            %MTIRPB - Retrieve an independent editable MTIRPB value
            %   [TRE, OK, STATUS] = OBJ.MTIRPB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar MTIRPB and OK=false.
            %
            %   See also nfx.MTIRPB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.MTIRPB(), index, options.ID);
        end

        function [tre, ok, status] = NBLOCA(obj, index, options) %#codegen
            %NBLOCA - Retrieve an independent editable NBLOCA value
            %   [TRE, OK, STATUS] = OBJ.NBLOCA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar NBLOCA and OK=false.
            %
            %   See also nfx.NBLOCA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.NBLOCA(), index, options.ID);
        end

        function [tre, ok, status] = PATCHB(obj, index, options) %#codegen
            %PATCHB - Retrieve an independent editable PATCHB value
            %   [TRE, OK, STATUS] = OBJ.PATCHB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar PATCHB and OK=false.
            %
            %   See also nfx.PATCHB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.PATCHB(), index, options.ID);
        end

        function [tre, ok, status] = PIAEQA(obj, index, options) %#codegen
            %PIAEQA - Retrieve an independent editable PIAEQA value
            %   [TRE, OK, STATUS] = OBJ.PIAEQA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar PIAEQA and OK=false.
            %
            %   See also nfx.PIAEQA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.PIAEQA(), index, options.ID);
        end

        function [tre, ok, status] = PIAEVA(obj, index, options) %#codegen
            %PIAEVA - Retrieve an independent editable PIAEVA value
            %   [TRE, OK, STATUS] = OBJ.PIAEVA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar PIAEVA and OK=false.
            %
            %   See also nfx.PIAEVA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.PIAEVA(), index, options.ID);
        end

        function [tre, ok, status] = PIAIMC(obj, index, options) %#codegen
            %PIAIMC - Retrieve an independent editable PIAIMC value
            %   [TRE, OK, STATUS] = OBJ.PIAIMC(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar PIAIMC and OK=false.
            %
            %   See also nfx.PIAIMC.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.PIAIMC(), index, options.ID);
        end

        function [tre, ok, status] = PIAPEB(obj, index, options) %#codegen
            %PIAPEB - Retrieve an independent editable PIAPEB value
            %   [TRE, OK, STATUS] = OBJ.PIAPEB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar PIAPEB and OK=false.
            %
            %   See also nfx.PIAPEB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.PIAPEB(), index, options.ID);
        end

        function [tre, ok, status] = PIATGB(obj, index, options) %#codegen
            %PIATGB - Retrieve an independent editable PIATGB value
            %   [TRE, OK, STATUS] = OBJ.PIATGB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar PIATGB and OK=false.
            %
            %   See also nfx.PIATGB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.PIATGB(), index, options.ID);
        end

        function [tre, ok, status] = PIXMTA(obj, index, options) %#codegen
            %PIXMTA - Retrieve an independent editable PIXMTA value
            %   [TRE, OK, STATUS] = OBJ.PIXMTA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar PIXMTA and OK=false.
            %
            %   See also nfx.PIXMTA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.PIXMTA(), index, options.ID);
        end

        function [tre, ok, status] = PRJPSB(obj, index, options) %#codegen
            %PRJPSB - Retrieve an independent editable PRJPSB value
            %   [TRE, OK, STATUS] = OBJ.PRJPSB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar PRJPSB and OK=false.
            %
            %   See also nfx.PRJPSB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.PRJPSB(), index, options.ID);
        end

        function [tre, ok, status] = REGPTB(obj, index, options) %#codegen
            %REGPTB - Retrieve an independent editable REGPTB value
            %   [TRE, OK, STATUS] = OBJ.REGPTB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar REGPTB and OK=false.
            %
            %   See also nfx.REGPTB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.REGPTB(), index, options.ID);
        end

        function [tre, ok, status] = REGPTC(obj, index, options) %#codegen
            %REGPTC - Retrieve an independent editable REGPTC value
            %   [TRE, OK, STATUS] = OBJ.REGPTC(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar REGPTC and OK=false.
            %
            %   See also nfx.REGPTC.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.REGPTC(), index, options.ID);
        end

        function [tre, ok, status] = RELCCA(obj, index, options) %#codegen
            %RELCCA - Retrieve an independent editable RELCCA value
            %   [TRE, OK, STATUS] = OBJ.RELCCA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar RELCCA and OK=false.
            %
            %   See also nfx.RELCCA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RELCCA(), index, options.ID);
        end

        function [tre, ok, status] = RSMAPA(obj, index, options) %#codegen
            %RSMAPA - Retrieve an independent editable RSMAPA value
            %   [TRE, OK, STATUS] = OBJ.RSMAPA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar RSMAPA and OK=false.
            %
            %   See also nfx.RSMAPA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RSMAPA(), index, options.ID);
        end

        function [tre, ok, status] = RSMDCA(obj, index, options) %#codegen
            %RSMDCA - Retrieve an independent editable RSMDCA value
            %   [TRE, OK, STATUS] = OBJ.RSMDCA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar RSMDCA and OK=false.
            %
            %   See also nfx.RSMDCA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RSMDCA(), index, options.ID);
        end

        function [tre, ok, status] = RSMECA(obj, index, options) %#codegen
            %RSMECA - Retrieve an independent editable RSMECA value
            %   [TRE, OK, STATUS] = OBJ.RSMECA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar RSMECA and OK=false.
            %
            %   See also nfx.RSMECA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RSMECA(), index, options.ID);
        end

        function [tre, ok, status] = S2EVPA(obj, index, options) %#codegen
            %S2EVPA - Retrieve an independent editable S2EVPA value
            %   [TRE, OK, STATUS] = OBJ.S2EVPA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar S2EVPA and OK=false.
            %
            %   See also nfx.S2EVPA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.S2EVPA(), index, options.ID);
        end

        function [tre, ok, status] = SECTGA(obj, index, options) %#codegen
            %SECTGA - Retrieve an independent editable SECTGA value
            %   [TRE, OK, STATUS] = OBJ.SECTGA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar SECTGA and OK=false.
            %
            %   See also nfx.SECTGA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.SECTGA(), index, options.ID);
        end

        function [tre, ok, status] = SNSPSB(obj, index, options) %#codegen
            %SNSPSB - Retrieve an independent editable SNSPSB value
            %   [TRE, OK, STATUS] = OBJ.SNSPSB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar SNSPSB and OK=false.
            %
            %   See also nfx.SNSPSB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.SNSPSB(), index, options.ID);
        end

        function [tre, ok, status] = SOURCB(obj, index, options) %#codegen
            %SOURCB - Retrieve an independent editable SOURCB value
            %   [TRE, OK, STATUS] = OBJ.SOURCB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar SOURCB and OK=false.
            %
            %   See also nfx.SOURCB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.SOURCB(), index, options.ID);
        end

        function [tre, ok, status] = STDIDC(obj, index, options) %#codegen
            %STDIDC - Retrieve an independent editable STDIDC value
            %   [TRE, OK, STATUS] = OBJ.STDIDC(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar STDIDC and OK=false.
            %
            %   See also nfx.STDIDC.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.STDIDC(), index, options.ID);
        end

        function [tre, ok, status] = STREOB(obj, index, options) %#codegen
            %STREOB - Retrieve an independent editable STREOB value
            %   [TRE, OK, STATUS] = OBJ.STREOB(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar STREOB and OK=false.
            %
            %   See also nfx.STREOB.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.STREOB(), index, options.ID);
        end

        function [tre, ok, status] = SYSIDA(obj, index, options) %#codegen
            %SYSIDA - Retrieve an independent editable SYSIDA value
            %   [TRE, OK, STATUS] = OBJ.SYSIDA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar SYSIDA and OK=false.
            %
            %   See also nfx.SYSIDA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.SYSIDA(), index, options.ID);
        end

        function [tre, ok, status] = USE00A(obj, index, options) %#codegen
            %USE00A - Retrieve an independent editable USE00A value
            %   [TRE, OK, STATUS] = OBJ.USE00A(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar USE00A and OK=false.
            %
            %   See also nfx.USE00A.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.USE00A(), index, options.ID);
        end
        % END published TRE accessors
        function [tre, ok, status] = ENGRDA(obj, index, options) %#codegen
            %ENGRDA - Retrieve an independent editable ENGRDA value
            %   [TRE, OK, STATUS] = OBJ.ENGRDA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar ENGRDA and OK=false.
            %
            %   See also nfx.ENGRDA.deserialize, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ENGRDA(), index, options.ID);
        end

        function [tre, ok, status] = CSCRNA(obj, index, options) %#codegen
            %CSCRNA - Retrieve an editable copy of a direct CSCRNA attachment
            %   [TRE, OK, STATUS] = OBJ.CSCRNA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.CSCRNA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar CSCRNA and OK=false.
            %
            %   See also tre, treCount, nfx.CSCRNA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CSCRNA(), index, options.ID);
        end

        function [tre, ok, status] = ICHIPB(obj, index, options) %#codegen
            %ICHIPB - Retrieve an editable copy of a direct ICHIPB attachment
            %   [TRE, OK, STATUS] = OBJ.ICHIPB(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.ICHIPB(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar ICHIPB and OK=false.
            %
            %   See also tre, treCount, nfx.ICHIPB.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ICHIPB(), index, options.ID);
        end

        function [tre, ok, status] = MTIMSA(obj, index, options) %#codegen
            %MTIMSA - Retrieve an editable copy of a direct MTIMSA attachment
            %   [TRE, OK, STATUS] = OBJ.MTIMSA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.MTIMSA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar MTIMSA and OK=false.
            %
            %   See also tre, treCount, nfx.MTIMSA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.MTIMSA(), index, options.ID);
        end

        function [tre, ok, status] = AIMIDB(obj, index, options) %#codegen
            %AIMIDB - Retrieve an editable copy of a direct AIMIDB attachment
            %   [TRE, OK, STATUS] = OBJ.AIMIDB(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.AIMIDB(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar AIMIDB and OK=false.
            %
            %   See also tre, treCount, nfx.AIMIDB.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.AIMIDB(), index, options.ID);
        end

        function [tre, ok, status] = ACFTB(obj, index, options) %#codegen
            %ACFTB - Retrieve an editable copy of a direct ACFTB attachment
            %   [TRE, OK, STATUS] = OBJ.ACFTB(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.ACFTB(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar ACFTB and OK=false.
            %
            %   See also tre, treCount, nfx.ACFTB.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ACFTB(), index, options.ID);
        end

        function [tre, ok, status] = HISTOA(obj, index, options) %#codegen
            %HISTOA - Retrieve an editable copy of a direct HISTOA attachment
            %   [TRE, OK, STATUS] = OBJ.HISTOA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.HISTOA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar HISTOA and OK=false.
            %
            %   See also tre, treCount, nfx.HISTOA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.HISTOA(), index, options.ID);
        end

        function [tre, ok, status] = BANDSB(obj, index, options) %#codegen
            %BANDSB - Retrieve an editable copy of a direct BANDSB attachment
            %   [TRE, OK, STATUS] = OBJ.BANDSB(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.BANDSB(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar BANDSB and OK=false.
            %
            %   See also tre, treCount, nfx.BANDSB.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.BANDSB(), index, options.ID);
        end

        function [tre, ok, status] = SENSRB(obj, index, options) %#codegen
            %SENSRB - Retrieve an editable copy of a direct SENSRB attachment
            %   [TRE, OK, STATUS] = OBJ.SENSRB(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.SENSRB(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar SENSRB and OK=false.
            %
            %   See also tre, treCount, nfx.SENSRB.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.SENSRB(), index, options.ID);
        end

        function [tre, ok, status] = RSMIDA(obj, index, options) %#codegen
            %RSMIDA - Retrieve an editable copy of a direct RSMIDA attachment
            %   [TRE, OK, STATUS] = OBJ.RSMIDA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.RSMIDA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar RSMIDA and OK=false.
            %
            %   See also tre, treCount, nfx.RSMIDA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RSMIDA(), index, options.ID);
        end

        function [tre, ok, status] = RSMPCA(obj, index, options) %#codegen
            %RSMPCA - Retrieve an editable copy of a direct RSMPCA attachment
            %   [TRE, OK, STATUS] = OBJ.RSMPCA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.RSMPCA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar RSMPCA and OK=false.
            %
            %   See also tre, treCount, nfx.RSMPCA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RSMPCA(), index, options.ID);
        end

        function [tre, ok, status] = RSMPIA(obj, index, options) %#codegen
            %RSMPIA - Retrieve an editable copy of a direct RSMPIA attachment
            %   [TRE, OK, STATUS] = OBJ.RSMPIA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.RSMPIA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar RSMPIA and OK=false.
            %
            %   See also tre, treCount, nfx.RSMPIA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RSMPIA(), index, options.ID);
        end

        function [tre, ok, status] = RSMGGA(obj, index, options) %#codegen
            %RSMGGA - Retrieve an editable copy of a direct RSMGGA attachment
            %   [TRE, OK, STATUS] = OBJ.RSMGGA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.RSMGGA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar RSMGGA and OK=false.
            %
            %   See also tre, treCount, nfx.RSMGGA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RSMGGA(), index, options.ID);
        end

        function [tre, ok, status] = RSMGIA(obj, index, options) %#codegen
            %RSMGIA - Retrieve an editable copy of a direct RSMGIA attachment
            %   [TRE, OK, STATUS] = OBJ.RSMGIA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.RSMGIA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar RSMGIA and OK=false.
            %
            %   See also tre, treCount, nfx.RSMGIA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RSMGIA(), index, options.ID);
        end

        function [tre, ok, status] = RSMAPB(obj, index, options) %#codegen
            %RSMAPB - Retrieve an editable copy of a direct RSMAPB attachment
            %   [TRE, OK, STATUS] = OBJ.RSMAPB(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.RSMAPB(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar RSMAPB and OK=false.
            %
            %   See also tre, treCount, nfx.RSMAPB.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RSMAPB(), index, options.ID);
        end

        function [tre, ok, status] = RSMECB(obj, index, options) %#codegen
            %RSMECB - Retrieve an editable copy of a direct RSMECB attachment
            %   [TRE, OK, STATUS] = OBJ.RSMECB(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.RSMECB(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar RSMECB and OK=false.
            %
            %   See also tre, treCount, nfx.RSMECB.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RSMECB(), index, options.ID);
        end

        function [tre, ok, status] = RSMDCB(obj, index, options) %#codegen
            %RSMDCB - Retrieve an editable copy of a direct RSMDCB attachment
            %   [TRE, OK, STATUS] = OBJ.RSMDCB(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.RSMDCB(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar RSMDCB and OK=false.
            %
            %   See also tre, treCount, nfx.RSMDCB.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RSMDCB(), index, options.ID);
        end

        function [tre, ok, status] = CSRLSB(obj, index, options) %#codegen
            %CSRLSB - Retrieve an editable copy of a direct CSRLSB attachment
            %   [TRE, OK, STATUS] = OBJ.CSRLSB(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.CSRLSB(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar CSRLSB and OK=false.
            %
            %   See also tre, treCount, nfx.CSRLSB.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CSRLSB(), index, options.ID);
        end

        function [tre, ok, status] = CSWRPB(obj, index, options) %#codegen
            %CSWRPB - Retrieve an editable copy of a direct CSWRPB attachment
            %   [TRE, OK, STATUS] = OBJ.CSWRPB(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.CSWRPB(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar CSWRPB and OK=false.
            %
            %   See also tre, treCount, nfx.CSWRPB.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CSWRPB(), index, options.ID);
        end

        function [tre, ok, status] = FCRNSA(obj, index, options) %#codegen
            %FCRNSA - Retrieve an editable copy of a direct FCRNSA attachment
            %   [TRE, OK, STATUS] = OBJ.FCRNSA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.FCRNSA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar FCRNSA and OK=false.
            %
            %   See also tre, treCount, nfx.FCRNSA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.FCRNSA(), index, options.ID);
        end

        function [tre, ok, status] = MATESA(obj, index, options) %#codegen
            %MATESA - Retrieve an editable copy of a direct MATESA attachment
            %   [TRE, OK, STATUS] = OBJ.MATESA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.MATESA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar MATESA and OK=false.
            %
            %   See also tre, treCount, nfx.MATESA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.MATESA(), index, options.ID);
        end

        function [tre, ok, status] = ILLUMB(obj, index, options) %#codegen
            %ILLUMB - Retrieve an editable copy of a direct ILLUMB attachment
            %   [TRE, OK, STATUS] = OBJ.ILLUMB(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.ILLUMB(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar ILLUMB and OK=false.
            %
            %   See also tre, treCount, nfx.ILLUMB.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ILLUMB(), index, options.ID);
        end

        function [tre, ok, status] = CSEXRB(obj, index, options) %#codegen
            %CSEXRB - Retrieve an editable copy of a direct CSEXRB attachment
            %   [TRE, OK, STATUS] = OBJ.CSEXRB(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.CSEXRB(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar CSEXRB and OK=false.
            %
            %   See also tre, treCount, nfx.CSEXRB.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CSEXRB(), index, options.ID);
        end

        function [tre, ok, status] = FREESA(obj, index, options) %#codegen
            %FREESA - Retrieve an editable copy of a direct FREESA attachment
            %   [TRE, OK, STATUS] = OBJ.FREESA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.FREESA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar FREESA and OK=false.
            %
            %   See also tre, treCount, nfx.FREESA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.FREESA(), index, options.ID);
        end

        function [tre, ok, status] = FSYNWA(obj, index, options) %#codegen
            %FSYNWA - Retrieve an editable copy of a direct FSYNWA attachment
            %   [TRE, OK, STATUS] = OBJ.FSYNWA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.FSYNWA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar FSYNWA and OK=false.
            %
            %   See also tre, treCount, nfx.FSYNWA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.FSYNWA(), index, options.ID);
        end

        function [tre, ok, status] = FASYWA(obj, index, options) %#codegen
            %FASYWA - Retrieve an editable copy of a direct FASYWA attachment
            %   [TRE, OK, STATUS] = OBJ.FASYWA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.FASYWA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar FASYWA and OK=false.
            %
            %   See also tre, treCount, nfx.FASYWA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.FASYWA(), index, options.ID);
        end

        function [tre, ok, status] = CONTXA(obj, index, options) %#codegen
            %CONTXA - Retrieve an editable copy of a direct CONTXA attachment
            %   [TRE, OK, STATUS] = OBJ.CONTXA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.CONTXA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar CONTXA and OK=false.
            %
            %   See also tre, treCount, nfx.CONTXA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CONTXA(), index, options.ID);
        end

        function [tre, ok, status] = J2KLRA(obj, index, options) %#codegen
            %J2KLRA - Retrieve an editable copy of a direct J2KLRA attachment
            %   [TRE, OK, STATUS] = OBJ.J2KLRA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.J2KLRA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar J2KLRA and OK=false.
            %
            %   See also tre, treCount, nfx.J2KLRA.deserialize
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.J2KLRA(), index, options.ID);
        end

        function [count, ok, status] = treCount(obj, tag) %#codegen
            %treCount - Count direct logical TRE attachments
            %   N = OBJ.treCount(TAG) counts matching logical attachments.
            %   N = OBJ.treCount() counts all types, including continuations
            %   as one attachment. Wrapper children are inspected separately.
            %
            %   See also tre, tre_ids, tre_records
            arguments
                obj (1,1) nfx.ImageSegment
                tag = ''
            end
            [count, ok, status] = countTRE(obj.tre_records, tag);
        end

        function [record, ok, status] = tre(obj, index, options) %#codegen
            %tre - Inspect one logical attachment through a scalar view
            %   [RECORD, OK, STATUS] = OBJ.tre(INDEX) selects all TRE types
            %   in insertion order. INDEX defaults to 1. OBJ.tre(ID=ID)
            %   selects a stable attachment identity. Failure returns a
            %   default scalar nfx.TRERecord and OK=false.
            %
            %   See also nfx.TRERecord, treCount
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [record, ok, status] = viewTRE( ...
                obj.tre_records, index, options.ID);
        end
    end
    methods
        function obj = ImageSegment(data, options) %#codegen
            %ImageSegment - Construct a segment without pixel conversion
            arguments
                data {mustBePixels} = zeros(0, 0, 'uint8')
                options.header (1,1) nfx.ImageHeader = nfx.ImageHeader()
            end
            obj.store = nfx.internal.TREStore();
            obj.compressed = nfx.JPEG2000.empty(1,0);
            obj.pixels = data;
            obj.stats = pixelStatistics(data);
            obj.headerValue = options.header;
        end
        function value = get.data(obj) %#codegen
            %get.data - Return native pixels, temporarily loading if deferred
            value = obj.pixels;
            if ~isempty(obj.source.path)
                if coder.target('MATLAB')
                    [loaded, ok, status] = obj.read();
                    if ~ok, error('nfx:ReadPixels', '%s: %s', status.code, status.message); end
                    value = loaded.pixels;
                else
                    error('nfx:DeferredPixels', ...
                        'Load deferred pixels in MATLAB before using generated code.');
                end
            end
        end
        function obj = set.data(obj, value) %#codegen
            %set.data - Replace pixels without an implicit type conversion
            mustBePixels(value);
            if ~isempty(obj.lossless) || nfx.internal.isLosslessJPEG(obj.source.entry.layout.ic)
                obj = obj.restoreNCLayout();
            end
            obj.pixels = value;
            obj.stats = pixelStatistics(value);
            if ~isempty(obj.source.path)
                obj.store = obj.store.withoutJPEG2000();
                if ~isempty(obj.source.j2klra), obj.store = obj.store.repack(); end
                obj.source = nfx.internal.emptyImageSource();
            end
            if ~isempty(obj.compressed)
                obj.store = obj.store.repack();
            end
            obj.compressed = nfx.JPEG2000.empty(1,0);
            obj.lossless = nfx.LosslessJPEG.empty(1, 0);
        end
        function value = get.header(obj) %#codegen
            %get.header - Derive structural fields on access
            if ~isempty(obj.source.path)
                value = deriveDeferred(obj.headerValue, ...
                    obj.source.entry.layout, obj.source.frames);
                return
            end
            stats = obj.stats;
            if strcmp(obj.headerValue.icat, 'PIXQUAL')
                stats.bits = max(stats.bits, qualityMinimumBits(obj.store.records));
            end
            value = derive(obj.headerValue, obj.pixels, stats, obj.lossless);
            if ~isempty(obj.compressed)
                value = withJPEG2000(value, obj.compressed.comrat, ...
                    obj.compressed.info.precision);
            end
        end
        function obj = set.header(obj, value) %#codegen
            %set.header - Replace editable image metadata
            arguments
                obj (1,1) nfx.ImageSegment
                value (1,1) nfx.ImageHeader
            end
            obj.headerValue = value;
        end
        function value = get.tre_ids(obj) %#codegen
            %get.tre_ids - Return attachment identifiers in insertion order
            value = obj.store.ids;
        end
        function value = get.tre_tags(obj) %#codegen
            %get.tre_tags - Return attachment tags in insertion order
            value = obj.store.tags;
        end
        function value = get.tre_records(obj) %#codegen
            %get.tre_records - Return physical snapshots for inspection
            snapshots = effectiveStore(obj);
            value = snapshots.records;
        end
        function [tre, ok, status] = RPC00B(obj, index, options) %#codegen
            %RPC00B - Decode one directly attached RPC00B snapshot
            %   TRE = RPC00B(OBJ) returns the first matching attachment, or
            %   a default scalar RPC00B when none can be decoded.
            %
            %   TRE = RPC00B(OBJ,INDEX) selects a one-based occurrence.
            %
            %   TRE = RPC00B(OBJ,ID=VALUE) selects a stable attachment ID.
            %
            %   [TRE,OK] = RPC00B(...) also reports retrieval success.
            %
            %   [TRE,OK,STATUS] = RPC00B(...) also returns diagnostics.
            arguments
                obj (1,1) nfx.ImageSegment
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RPC00B(), index, options.ID);
        end
        function value = get.lish(obj) %#codegen
            %get.lish - Derive the subheader length with whole-record overflow
            snapshots = effectiveStore(obj);
            [inline, user, overflow, overflowUser] = snapshots.modelAreas(99985);
            h = obj.header;
            bands = obj.number_bands;
            value = 426 + 13*bands + 5*(bands > 9) + ...
                60*~strcmp(h.icords, ' ') + 80*h.nicom + numel(inline) + numel(user) + ...
                3*(~isempty(inline) || (~isempty(overflow) && ~overflowUser)) + ...
                3*(~isempty(user) || (~isempty(overflow) && overflowUser)) + ...
                numel(h.comrat);
        end
        function value = get.li(obj) %#codegen
            %get.li - Derive output length, including an edited NC grid
            if ~isempty(obj.source.path) && ~strcmp(obj.source.entry.layout.ic, 'NC')
                value = obj.source.entry.location.dataLength; return
            end
            h = obj.header;
            if ~isempty(obj.compressed), value = numel(obj.compressed.codestream); return; end
            if ~isempty(obj.lossless), value = numel(obj.lossless.codestream); return; end
            value = h.nbpr * h.nbpc * h.nppbh * h.nppbv * ...
                obj.number_bands * obj.number_frames * (h.nbpp / 8);
        end
        function value = get.number_frames(obj) %#codegen
            %get.number_frames - Derive the stored frame count
            value = size(obj.pixels,4);
            if ~isempty(obj.source.path), value = obj.source.frames; end
        end
        function value = get.number_bands(obj) %#codegen
            %get.number_bands - Return the band count without pixel I/O
            value = size(obj.pixels, 3);
            if ~isempty(obj.source.path), value = obj.source.entry.layout.bands; end
        end
        function value = get.pixelsLoaded(obj) %#codegen
            %get.pixelsLoaded - Identify retained native pixel data
            value = isempty(obj.source.path) && ~isempty(obj.pixels);
        end
        function value = get.isIndexed(obj)
            %get.isIndexed - Accommodate objects saved before index support
            value = isfield(obj.source, 'directory') && obj.source.directory.ready;
        end
        function [obj, ok, status] = index(obj, options)
            %INDEX - Return a deferred image prepared for repeated readRegion
            %   [IMAGE, OK, STATUS] = IMAGE.index() retains addressing data
            %   without decoding pixels. Keep the returned image. Loaded
            %   images are unchanged. NC uses arithmetic, C5 may scan all
            %   frames, M5 can use its mask and C8 uses the tile directory.
            %   MaxBytes bounds inspected image bytes. MemoryWarningBytes
            %   controls the advisory threshold. Failure preserves the input.
            %
            %   See also isIndexed, readRegion, nfx.File.indexImages
            arguments
                obj (1,1) nfx.ImageSegment
                options.MaxBytes = obj.source.maxBytes
                options.MemoryWarningBytes = obj.source.memoryWarningBytes
            end
            if ~nfx.internal.validReadLimit(options.MaxBytes) || ...
                    ~nfx.internal.validMemoryWarning(options.MemoryWarningBytes)
                ok = false; status = nfx.internal.readStatus();
                status.pixels_complete = obj.pixelsLoaded;
                status.code = 'InvalidInput';
                status.message = 'Supply positive MaxBytes and nonnegative MemoryWarningBytes.';
            else
                metadata = numel(obj.source.fileHeader) + numel(obj.source.imageHeader);
                threshold = max(0, options.MemoryWarningBytes - 2 * metadata);
                [obj, ok, status] = obj.prepareIndex(options.MaxBytes, threshold);
            end
            status = obj.readCoverage(status);
        end
        function [obj, ok, status] = read(obj, options)
            %READ - Retain pixels from this segment's deferred source
            %   OBJ = READ(OBJ) returns an updated independent image value.
            %   [OBJ, OK, STATUS] also reports a source or decoding failure.
            %   Failure leaves OBJ unchanged. Already loaded data is retained.
            %
            %   ... = READ(...,MaxPixels=N,MaxBytes=M) overrides the stored
            %   sample and encoded-payload limits for this read operation.
            %   MemoryWarningBytes overrides the retained advisory threshold.
            %   Backend (auto/native/matlab) and Threads override stored
            %   choices. JPEG2000Backend and JPEG2000Threads apply to C8.
            %
            %   See also nfx.File.readSegment, pixelsLoaded
            arguments
                obj (1,1) nfx.ImageSegment
                options.MaxPixels = obj.source.maxPixels
                options.MaxBytes = obj.source.maxBytes
                options.MemoryWarningBytes = obj.source.memoryWarningBytes
                options.Backend
                options.Threads
                options.JPEG2000Backend
                options.JPEG2000Threads
            end
            status = nfx.internal.readStatus(); ok = false;
            [decoder, validDecoder] = nfx.internal.readerOptions( ...
                options, nfx.internal.sourceDecoder(obj.source));
            if ~nfx.internal.validReadLimit(options.MaxPixels) || ...
                    ~nfx.internal.validReadLimit(options.MaxBytes) || ...
                    ~nfx.internal.validMemoryWarning(options.MemoryWarningBytes) || ...
                    ~validDecoder
                status.code = 'InvalidInput';
                status.message = ['Read limits must be positive finite double integers; ' ...
                    'MemoryWarningBytes must be nonnegative (Inf allowed). Check decoder options.'];
            elseif isempty(obj.source.path)
                ok = true;
            else
                [obj, ok, status] = obj.loadDeferred(options, decoder);
                if ok, return; end
            end
            status = obj.readCoverage(status);
        end
        function [values, ok, status] = readRegion(obj, options)
            %READREGION - Return a chip or a JPEG2000 resolution level
            %   PIXELS = READREGION(OBJ,Rows=[R1 R2],Columns=[C1 C2]) reads
            %   all bands and frames within inclusive, one-based source
            %   coordinates. Omitted ranges cover the whole dimension.
            %   Frame=K selects one one-based frame. For NC motion blocks
            %   only that frame's band planes are read in each touched block.
            %
            %   PIXELS = READREGION(OBJ,Reduction=L) decodes JPEG2000 at
            %   resolution 1/2^L. L defaults to zero. At levels 1 to 5,
            %   each range endpoint maps to ceil(endpoint / 2^L).
            %
            %   [PIXELS, OK, STATUS] reports errors with empty PIXELS.
            %   This host method leaves the original pixel state unchanged.
            %   The decoder and budget options match READ. MaxPixels counts
            %   returned samples across all bands and frames.
            %
            %   See also read, pixelsLoaded, nfx.File.readSegment
            arguments
                obj (1,1) nfx.ImageSegment
                options.Rows
                options.Columns
                options.Frame
                options.Reduction = 0
                options.MaxPixels = obj.source.maxPixels
                options.MaxBytes = obj.source.maxBytes
                options.MemoryWarningBytes = obj.source.memoryWarningBytes
                options.Backend
                options.Threads
                options.JPEG2000Backend
                options.JPEG2000Threads
            end
            [values, ok, status] = readImageRegion(obj.source, obj.pixels, ...
                obj.compressed, options);
            status = obj.readCoverage(status);
        end
        function disp(obj)
            %DISP - Display image summaries without triggering pixel reads
            for k = 1:numel(obj)
                h = obj(k).header;
                fprintf('  nfx.ImageSegment: %g x %g x %g, %g frame(s), pixelsLoaded=%d\n', ...
                    h.nrows, h.ncols, obj(k).number_bands, ...
                    obj(k).number_frames, obj(k).pixelsLoaded);
            end
        end
        function value = padMask(obj, options)
            %PADMASK - Return a logical rows-by-columns mask of M5 fill
            %   TRUE denotes an omitted block or a pad pixel in a block
            %   flagged by TMR. An RGB pixel must match TPXCD in all bands.
            %   Deferred M5 pixels load temporarily. Other encodings return
            %   an all-false mask. Read explicitly first to retain pixels.
            %   MaxPixels and MemoryWarningBytes default to the read limits
            %   of a deferred source, otherwise FLINTMAX and 4 GiB.
            arguments
                obj (1,1) nfx.ImageSegment
                options.MaxPixels = obj.source.maxPixels
                options.MemoryWarningBytes = obj.source.memoryWarningBytes
            end
            if ~nfx.internal.validReadLimit(options.MaxPixels) || ...
                    ~nfx.internal.validMemoryWarning(options.MemoryWarningBytes)
                error('nfx:InvalidInput', 'Check MaxPixels and MemoryWarningBytes.');
            end
            h = obj.header;
            count = h.nrows * h.ncols;
            if count > options.MaxPixels
                error('nfx:ReadPixels', 'ResourceLimit. Mask pixels exceed MaxPixels.');
            end
            threshold = options.MemoryWarningBytes;
            if ~strcmp(h.ic, 'M5')
                nfx.internal.warnMemory(count, threshold);
                value = false(h.nrows, h.ncols);
                return
            end
            if ~obj.pixelsLoaded
                [obj, ok, status] = obj.read(MaxPixels=options.MaxPixels, ...
                    MemoryWarningBytes=max(0, threshold - count));
                if ~ok, error('nfx:ReadPixels', '%s: %s', status.code, status.message); end
            else
                nfx.internal.warnMemory(count, threshold);
            end
            spec = obj.lossless.info;
            mask = spec.mask;
            value = false(spec.rows, spec.columns);
            for k = find(mask.omitted | mask.hasPad)
                [rows, cols] = nfx.internal.jpegBlockBounds(spec, k);
                if mask.omitted(k)
                    value(rows, cols) = true;
                else
                    value(rows, cols) = all(obj.pixels(rows, cols, :) == mask.tpxcd, 3);
                end
            end
        end

        function value = get.compression(obj)
            %get.compression - Return the immutable encoding snapshot
            value = obj.compressed;
            if ~isempty(obj.lossless), value = obj.lossless; end
        end
        function obj = compress(obj, encoder, options)
            %COMPRESS - Capture an experimental OpenJPEG lossless codestream
            %   OBJ = COMPRESS(OBJ,ENCODER) selects NPJE using the supplied
            %   OpenJPEG 2.5.4 Windows executable. Native pixels remain in DATA.
            %   OBJ = COMPRESS(OBJ,Backend="mex") uses in-memory MEX instead.
            %   Without ENCODER, auto (default) also selects MEX. Threads=1
            %   is the default for either encoder; build with buildOpenJPEGMex.
            %
            %   OBJ = COMPRESS(...,Profile=VALUE) selects NPJE or EPJE. Single
            %   frames with right justification and 1024-square blocks are
            %   supported, including individual frames of motion imagery.
            %   ABPP and NBPP both describe native codestream precision. Pixel
            %   edits restore NC storage; other encoding edits need validation.
            %   MemoryWarningBytes defaults to 4 GiB; Inf disables warnings.
            arguments
                obj (1,1) nfx.ImageSegment
                encoder {mustBeTextScalar} = ''
                options.Profile {mustBeTextScalar, mustBeMember(options.Profile,{'NPJE','EPJE'})} = 'NPJE'
                options.MemoryWarningBytes = 4 * 2^30
                options.Backend {mustBeTextScalar, mustBeMember(options.Backend, {'auto', 'cli', 'mex'})} = 'auto'
                options.Threads = 1
            end
            if ~nfx.internal.validMemoryWarning(options.MemoryWarningBytes)
                error('nfx:MemoryWarningBytes', 'MemoryWarningBytes must be nonnegative (Inf allowed).');
            end
            requireValid(validate(obj));
            if ~isempty(obj.source.path)
                [obj, loaded, status] = obj.read(MemoryWarningBytes=options.MemoryWarningBytes);
                if ~loaded, error('nfx:ReadPixels', '%s', status.message); end
            end
            h = obj.header;
            if obj.number_frames ~= 1 || ~strcmp(h.pjust,'R') || h.nppbh ~= 1024 || h.nppbv ~= 1024
                error('nfx:JPEG2000Scope','Compression requires one frame, right justification, and 1024-square blocks.');
            end
            obj.compressed = nfx.JPEG2000(obj.pixels,encoder,Profile=options.Profile, ...
                MemoryWarningBytes=options.MemoryWarningBytes, ...
                Backend=options.Backend, Threads=options.Threads);
            obj.lossless = nfx.LosslessJPEG.empty(1, 0);
            obj.store = obj.store.repack();
        end
        function obj = uncompress(obj)
            %UNCOMPRESS - Restore uncompressed storage from retained pixels
            %   OBJ = UNCOMPRESS(OBJ) drops the codestream and derived J2KLRA.
            %   DATA is unchanged. For a left-justified JPEG with narrower
            %   storage, NC uses right justification and the stored precision
            %   as ABPP so the numeric samples are preserved.
            arguments
                obj (1,1) nfx.ImageSegment
            end
            if ~isempty(obj.source.path)
                [obj, loaded, status] = obj.read();
                if ~loaded, error('nfx:ReadPixels', '%s', status.message); end
            end
            if ~isempty(obj.compressed)
                obj.store = obj.store.repack();
            end
            if ~isempty(obj.lossless)
                obj = obj.restoreNCLayout();
                obj.lossless = nfx.LosslessJPEG.empty(1, 0);
            end
            obj.compressed = nfx.JPEG2000.empty(1,0);
        end
        function obj = plus(obj, tre) %#codegen
            %PLUS - Append a serialized TRE snapshot
            %   OBJ = OBJ + TRE validates TRE and appends its current state.
            %   Later edits to TRE leave OBJ unchanged. Use TRE_IDS to select
            %   an attachment for removal. Placement is checked on attachment.
            arguments
                obj (1,1) nfx.ImageSegment
                tre (1,1) nfx.TRE
            end
            obj.store = obj.store.attach(tre, 'image');
            if isa(tre, 'nfx.MTIMSA')
                snapshots = effectiveStore(obj);
                snapshots = snapshots.restoreLayout();
                obj.store = snapshots.withoutJPEG2000();
            end
        end
        function obj = removeTRE(obj, id) %#codegen
            %removeTRE - Remove one attachment without reordering others
            %   OBJ = removeTRE(OBJ,ID) removes the attachment identified in
            %   OBJ.tre_ids. Removed IDs are not reused within this collection.
            arguments
                obj (1,1) nfx.ImageSegment
                id {mustBeMetadata(id, 1, 9007199254740991, 1), mustBeFinite}
            end
            records = obj.store.records;
            if any([records.id] == id & strcmp({records.tag}, 'MTIMSA'))
                obj.store = obj.store.retain([records.id] ~= id, effectiveStore(obj));
            else
                obj.store = obj.store.remove(id);
            end
        end
        function report = validate(obj) %#codegen
            %VALIDATE - Check the supported image and attached metadata
            %   REPORT = VALIDATE(OBJ) aggregates header and segment issues.
            %   Repeated RPC00B attachments can be edited and removed, but a
            %   writable image may contain at most one RPC00B model.
            arguments
                obj (1,1) nfx.ImageSegment
            end
            report = validateStructure(obj);
            snapshots = effectiveStore(obj);
            [extended,user,overflow,~] = snapshots.modelAreas(99985);
            if ~isempty(overflow)
                codes = snapshots.overflowMarkings;
                report = markingReport(report, codes.clsy, codes.ctlh);
            end
            item = struct('owner',1,'offset',0,'data',zeros(1,0,'uint8'));
            areas = repmat(item,1,3);
            areas(1).data = user; areas(2).data = extended; areas(2).offset = numel(user);
            areas(3).data = overflow; areas(3).offset = numel(user)+numel(extended);
            [contexts,child] = frameContexts(contextNodes(areas),obj);
            report = mergeReport(report,child,'');
            if child.valid, report = mergeReport(report,contextImageReport(contexts,obj),''); end
            report = mergeReport(report, securityDocumentReport( ...
                obj.store.records, '', obj.headerValue.isclsy, obj.headerValue.isctlh), '');
        end
    end

    methods (Hidden)
        function count = sourceBytes(obj)
            %sourceBytes - Input bytes can differ from LI after NC reblocking
            count = obj.source.entry.location.dataLength;
        end
        function same = sameStorage(obj, other)
            %sameStorage - Compare imported pixels or deferred identities
            a = obj.source; b = other.source;
            if isempty(a.path) || isempty(b.path)
                same = isempty(a.path) && isempty(b.path) && isequal(obj.pixels, other.pixels);
            else
                same = strcmp(a.path, b.path) && a.length == b.length && ...
                    a.modified == b.modified && a.index == b.index && ...
                    isequal(a.entry.location, b.entry.location) && ...
                    isequal(a.imageHeader, b.imageHeader) && isequal(a.fileHeader, b.fileHeader);
            end
        end
    end
    methods (Access = ?nfx.MotionBlock)
        function obj = separateTiming(obj) %#codegen
            %separateTiming - The parent MotionBlock supplies MTIMSA
            if ~isempty(obj.source.path), obj.source.separateTiming = true; end
        end
    end
    methods (Access = ?nfx.File)
        function obj = readLimits(obj, maxPixels, maxBytes, threshold)
            if ~isempty(obj.source.path)
                obj.source.maxPixels = maxPixels;
                obj.source.maxBytes = maxBytes;
                obj.source.memoryWarningBytes = threshold;
            end
        end
        function verifyCopyLayout(obj)
            %verifyCopyLayout - Only metadata unrelated to storage may change
            entry = obj.source.entry;
            h = obj.header;
            original = deriveDeferred(entry.header, entry.layout, obj.source.frames);
            if h.automaticPrecision() || layoutChanged(h, nfx.internal.jpegLayout(entry)) || ...
                    ~strcmp(h.icat, original.icat) || ...
                    ~isequaln(h.isubcat, original.isubcat) || ...
                    ~isequal(h.isubcat_text, original.isubcat_text) || ...
                    obj.li ~= entry.location.dataLength
                error('nfx:PassThrough', ['Deferred pixel layout, precision or band metadata ' ...
                    'changed. Use the default validated write.']);
            end
        end

        function checkSource(obj)
            %checkSource - Recheck each original identity before publication
            [~, ok, status] = nfx.internal.loadImageSource(obj.source, ...
                0, @(~) deal([], nfx.internal.readStatus()));
            if ~ok, error('nfx:ReadPixels', '%s: %s', status.code, status.message); end
        end

        function count = copyPixels(obj, fid, threshold)
            %copyPixels - Transfer only after binding to the original headers
            s = obj.source;
            [count, ok, status] = nfx.internal.loadImageSource(s, obj.li, ...
                @(input) copyImageSource(input, s, fid, threshold));
            if ~ok, error('nfx:ReadPixels', '%s: %s', status.code, status.message); end
        end

        function [count, abpp] = writeDeferred(obj, fid, plan, k, options)
            %writeDeferred - Release this segment before decoding the next
            [image, ok, status] = obj.read(MaxPixels=options.MaxPixels, ...
                MaxBytes=options.MaxBytes, MemoryWarningBytes=Inf);
            if ~ok
                error('nfx:ReadPixels', 'Image %d, %s: %s', k, status.code, status.message);
            end
            raw = image.subheader(plan.imageAreas(k).data, plan.imageOverflow(k), ...
                plan.imageUserAreas(k).data, plan.imageUserOverflow(k));
            abpp = image.header.abpp;
            count = writeBytes(fid, raw);
            count = count + image.writePixels(fid);
        end

        function [images, ok, status] = readWavelets(images, options, threads)
            %readWavelets - Inspect each deferred member before one native call
            % The caller commits these values only if the entire read succeeds.
            count = numel(images);
            streams = cell(1, count); snapshots = cell(1, count);
            pending = nfx.internal.readStatus();
            for k = 1:count
                descriptor = images(k).source;
                [bytes, ok, status] = nfx.internal.loadImageSource(descriptor, options.MaxBytes);
                if ok
                    [snapshots{k}, ok, status] = nfx.JPEG2000.inspectRead( ...
                        bytes, descriptor.entry, images(k).tre_records, options.MaxPixels);
                end
                if ~ok
                    status.index = k; status.path = descriptor.path;
                    status.pixels_complete = false;
                    if k == 1, return; end
                    pending = status;
                    count = k - 1;
                    break
                end
                streams{k} = bytes;
            end
            [decoded, batchOK, status] = nfx.internal.nativeRead( ...
                'j2k', streams(1:count), options.MaxPixels, threads);
            if ~batchOK
                k = max(1, status.index);
                status.index = k;
                status.path = images(k).source.path;
                status.offset = images(k).source.entry.location.dataOffset;
                status.pixels_complete = false;
                pending = status;
                count = k - 1;
            end
            % Return the first error in selection order across inspection,
            % decoding and pixel validation. A failed gateway discards every
            % output. Only in that case decode the preceding members singly,
            % using the same verified buffers, to check for earlier errors.
            for k = 1:count
                status = nfx.internal.readStatus();
                status.index = k; status.scope = 'image';
                status.path = images(k).source.path;
                status.offset = images(k).source.entry.location.dataOffset;
                status.pixels_complete = false;
                if batchOK
                    memberPixels = decoded{k};
                else
                    [memberPixels, ok, child] = nfx.internal.nativeRead( ...
                        'j2k', streams{k}, options.MaxPixels, threads);
                    if ~ok
                        status.code = child.code; status.message = child.message; return
                    end
                end
                if ~nfx.JPEG2000.matches(snapshots{k}.info, memberPixels)
                    ok = false; status.code = 'MalformedFile';
                    status.message = 'JPEG2000 decoded samples disagree with the codestream.';
                    return
                end
                [images(k), ok, status] = images(k).retainPixels( ...
                    memberPixels, snapshots{k}, nfx.LosslessJPEG.empty(1, 0), status);
                if ~ok, return; end
            end
            ok = strcmp(pending.code, 'OK');
            if ~ok, status = pending; end
        end

        function value = readDecoder(obj, options)
            %readDecoder - Resolve per-image preferences before memory planning
            value = nfx.internal.readerOptions(options, nfx.internal.sourceDecoder(obj.source));
        end

        function value = hasDeferredPixels(obj) %#codegen
            %hasDeferredPixels - Distinguish a source from an empty new image
            value = ~isempty(obj.source.path);
        end

        function [obj, ok, status, used, retained] = prepareIndex(obj, budget, threshold)
            %prepareIndex - Share exactly the same checks for file and image calls
            used = 0; retained = 0;
            if isempty(obj.source.path)
                ok = true; status = nfx.internal.readStatus();
                status.pixels_complete = obj.pixelsLoaded; return
            end
            source = obj.source;
            select = @(fid) indexImageSource(fid, source, budget, threshold);
            [table, ok, status] = nfx.internal.loadImageSource(source, budget, select);
            status.pixels_complete = false;
            if ok && ~obj.isIndexed
                table.ready = true;
                obj.source.directory = table;
                used = table.cost;
                retained = obj.indexBytes();
            end
        end

        function count = indexBytes(obj)
            %indexBytes - Count retained variable-size addressing arrays
            count = 0;
            if obj.isIndexed
                d = obj.source.directory;
                count = numel(d.prefix) + 16 * numel(d.offsets) + numel(d.hasPad);
            end
        end

        function obj = restoreTRELayout(obj, hint) %#codegen
            %restoreTRELayout - Reuse placement only for unchanged snapshots
            snapshots = effectiveStore(obj);
            snapshots = snapshots.restoreLayout(hint);
            obj.store = snapshots.withoutJPEG2000();
        end
        function report = validateStructure(obj, separateTiming) %#codegen
            %validateStructure - Check storage before resolving metadata contexts
            if nargin < 2, separateTiming = false; end
            report = newReport('NITF 2.1 image segment');
            report = mergeReport(report, unknownTREReport(obj.store.records), 'tre_records.');
            report = mergeReport(report, validate(obj.header), 'header.');
            h = obj.header;
            report = addIssue(report,strcmp(h.ic, 'C8') && ...
                (h.nppbh ~= 1024 || h.nppbv ~= 1024 || ~strcmp(h.pjust,'R') || obj.number_frames ~= 1), ...
                'JPEG2000Snapshot','compression','Restore 1024-square blocks and right justification, or uncompress the image.', ...
                'BPJ2K01.20, Table 8-2 and Appendices D/E');
            if nfx.internal.isLosslessJPEG(h.ic)
                if isempty(obj.lossless)
                    mismatch = layoutChanged(h, nfx.internal.jpegLayout(obj.source.entry));
                else
                    mismatch = layoutChanged(h, obj.lossless.info);
                end
                report = addIssue(report, mismatch, 'LosslessJPEGSnapshot', ...
                    'compression', 'Restore the original JPEG layout or uncompress the image.', ...
                    'JBP 2025.1, Table G-1 and MIL-STD-188-198A, Table XV');
            end
            reference = 'JBP 2025.1, 5.9 and 5.13; STDI-0002-1 App E, E.3.12';
            if ~isempty(obj.source.path)
                report.complete = false;
                report.issues(end + 1) = struct('severity', 'warning', ...
                    'id', 'PixelsDeferred', 'field', 'data', ...
                    'message', 'Pixel-dependent checks require an explicit read.', ...
                    'reference', 'NFX deferred image read contract');
            end
            report = addIssue(report, isempty(obj.pixels) && isempty(obj.source.path), 'PixelsRequired', ...
                'data', 'Attach a nonempty pixel array.', reference);
            report = addIssue(report, sum(strcmp({obj.store.records.tag}, 'RPC00B')) > 1, ...
                'DuplicateRPC', 'tre_ids', 'Remove duplicate RPC00B attachments before writing.', reference);
            report = mergeReport(report, motionImageReport(obj.store.records, ...
                obj.header, obj.number_frames, separateTiming), 'motion.');
            report = addIssue(report, obj.li > 9999999998 || obj.lish > 999998, ...
                'Length', 'li/lish', 'Image data or subheader exceeds its NITF length field.', reference);
        end
        function value = subheader(obj, inline, overflow, user, userOverflow) %#codegen
            %SUBHEADER - Serialize the preflight-selected metadata areas
            value = bytes(obj.header, inline, overflow, user, userOverflow);
        end
        function [inline, user, overflow, overflowUser, markings] = areas(obj) %#codegen
            %AREAS - Partition whole records for the owning file
            snapshots = effectiveStore(obj);
            [inline, user, overflow, overflowUser] = snapshots.modelAreas(99985);
            markings = snapshots.overflowMarkings;
        end
        function value = explicitLevel(obj) %#codegen
            %explicitLevel - Return the caller's level or an automatic marker
            value = explicitLevel(obj.headerValue);
        end
        function obj = resolveLevel(obj, value) %#codegen
            %resolveLevel - Refresh the containing file's display default
            obj.headerValue = resolveLevel(obj.headerValue, value);
        end
        function count = writePixels(obj, fid) %#codegen
            %writePixels - Stream band-interleaved blocks in big-endian order
            h = obj.header;
            if ~isempty(obj.compressed)
                count = writeBytes(fid,obj.compressed.codestream); return
            end
            if ~isempty(obj.lossless)
                count = writeBytes(fid, obj.lossless.codestream); return
            end
            count = 0;
            for blockRow = 1:h.nbpc
                rows = (blockRow-1)*h.nppbv+1:min(blockRow*h.nppbv, h.nrows);
                for blockCol = 1:h.nbpr
                    cols = (blockCol-1)*h.nppbh+1:min(blockCol*h.nppbh, h.ncols);
                    for frame = 1:obj.number_frames
                        for band = 1:size(obj.pixels, 3)
                            buffer = nfx.internal.pixelBlockBytes(obj.pixels, ...
                                rows, cols, frame, band, h.nppbh, h.nppbv);
                            count = count + writeBytes(fid, buffer);
                        end
                    end
                end
            end
        end
    end
    methods (Access = private)
        function status = readCoverage(obj, status)
            coverage = mergeReport(unknownTREReport(obj.store.records), ...
                securityDocumentReport(obj.store.records, ''), '');
            h = obj.header;
            coverage = markingReport(coverage, h.isclsy, h.isctlh);
            status.metadata_complete = nfx.internal.metadataComplete(coverage) && ...
                ~obj.hasMarkedOverflow();
            status.pixels_complete = obj.pixelsLoaded;
        end
        function yes = hasMarkedOverflow(obj)
            codes = obj.store.overflowMarkings;
            yes = ~isempty(codes.clsy) || ~isempty(codes.ctlh);
            if yes
                [~, ~, excess] = obj.areas();
                yes = ~isempty(excess);
            end
        end
        function [obj, ok, status] = loadDeferred(obj, options, decoder)
            source = obj.source;
            [~, samples, ok, status] = nfx.internal.imageShape(source.entry);
            status.pixels_complete = false;
            if ~ok, return; end
            if samples > options.MaxPixels
                ok = false; status.code = 'ResourceLimit';
                status.message = sprintf('Image requires %.0f samples; MaxPixels is %.0f.', ...
                    samples, options.MaxPixels);
                status.path = source.path; status.index = source.index; return
            end
            if source.entry.location.dataLength <= options.MaxBytes
                if ~strcmp(source.entry.layout.ic, 'C8') && ...
                        strcmp(decoder.backend, 'native') && ~nfx.internal.hasNativeReader()
                    ok = false; status.code = 'MissingDependency';
                    status.path = source.path; status.index = source.index;
                    status.message = 'Run buildNativeReader or select Backend="matlab".';
                    return
                end
                [retained, workspace] = nfx.internal.imageReadMemory(obj, 1, decoder);
                nfx.internal.warnMemory(retained + workspace, options.MemoryWarningBytes);
            end
            [bytes, ok, status] = nfx.internal.loadImageSource(source, options.MaxBytes);
            if ~ok, status.pixels_complete = false; return; end
            entry = source.entry; entry.location.dataOffset = 0;
            snapshot = nfx.JPEG2000.empty(1, 0);
            jpeg = nfx.LosslessJPEG.empty(1, 0);
            if strcmp(entry.layout.ic, 'C8')
                [snapshot, decodedPixels, ok, status] = nfx.JPEG2000.restoreRead( ...
                    bytes, entry, obj.tre_records, options.MaxPixels, ...
                    decoder.jpeg2000Backend, decoder.jpeg2000Threads);
            elseif nfx.internal.isLosslessJPEG(entry.layout.ic)
                [jpeg, decodedPixels, ok, status] = nfx.LosslessJPEG.restoreRead( ...
                    bytes, entry, options.MaxPixels, decoder);
            else
                [decodedPixels, ok, status] = nfx.internal.readNC( ...
                    bytes, entry, source.frames, options.MaxPixels, decoder);
            end
            status.path = source.path; status.index = source.index;
            status.scope = 'image'; status.pixels_complete = false;
            if ~isnan(status.offset)
                status.offset = status.offset + source.entry.location.dataOffset;
            end
            if ~ok, return; end
            [obj, ok, status] = obj.retainPixels(decodedPixels, snapshot, jpeg, status);
            if ~ok && isnan(status.offset)
                status.offset = source.entry.location.dataOffset;
            end
        end
        function [obj, ok, status] = retainPixels(obj, decodedPixels, snapshot, jpeg, status)
            %retainPixels - Recheck original and edited headers before committing
            source = obj.source;
            decodedStats = pixelStatistics(decodedPixels);
            originalHeader = derive(source.entry.header, decodedPixels, decodedStats, jpeg);
            if ~isempty(snapshot)
                originalHeader = withJPEG2000(originalHeader, ...
                    snapshot.comrat, snapshot.info.precision);
            end
            originalReport = originalHeader.validate();
            if ~originalReport.valid
                ok = false; status.code = 'MalformedFile';
                status.message = originalReport.issues(1).message; return
            end
            % An edited category must not hide illegal codes in the source.
            if strcmp(originalHeader.icat, 'CLOUD') && ...
                    ~validCloudSamples(decodedPixels, originalHeader.isubcat_text)
                ok = false; status.code = 'MalformedFile';
                status.message = 'Invalid cloud values in the source image.'; return
            end
            candidate = obj;
            candidate.pixels = decodedPixels; candidate.stats = decodedStats;
            candidate.compressed = snapshot;
            candidate.lossless = jpeg;
            candidate.source = nfx.internal.emptyImageSource();
            candidate.store = candidate.store.withoutJPEG2000();
            % Only the act of reading a motion block may use external
            % timing. Standalone validation and writing still require MTIMSA.
            separate = isfield(source, 'separateTiming') && source.separateTiming;
            report = candidate.validateStructure(separate);
            report = mergeReport(report, ...
                cloudPixelReport(candidate.store.records, candidate), '');
            report = mergeReport(report, ...
                securityDocumentReport(candidate.store.records, '', ...
                candidate.headerValue.isclsy, candidate.headerValue.isctlh), '');
            status.metadata_complete = nfx.internal.metadataComplete(report) && ...
                ~candidate.hasMarkedOverflow();
            ok = report.valid;
            if ~ok
                status.code = 'MalformedFile';
                status.message = report.issues(1).message; return
            end
            obj = candidate; status.pixels_complete = true;
        end

        function obj = restoreNCLayout(obj) %#codegen
            % Preserve numeric values when moving to wider NC containers.
            h = obj.header;
            if strcmp(h.pjust, 'L') && ~any(h.nbpp == [8 16])
                obj.headerValue.pjust = 'R';
                obj.headerValue.abpp = h.nbpp;
            end
            if h.nppbh == 0, obj.headerValue.nppbh = min(1024, h.ncols); end
            if h.nppbv == 0, obj.headerValue.nppbv = min(1024, h.nrows); end
        end

        function store = effectiveStore(obj)
            %effectiveStore - Append derived metadata without attachment IDs
            store = obj.store;
            if ~isempty(obj.compressed), store = store.withJPEG2000(obj.compressed.j2klra); end
            if ~isempty(obj.source.j2klra), store = store.withJPEG2000(obj.source.j2klra); end
        end
    end
end

function changed = layoutChanged(h, spec) %#codegen
    changed = ~isequal([h.nppbv h.nppbh], spec.blockFields) || ...
        ~strcmp(h.pjust, spec.justification) || h.abpp ~= spec.abpp || ...
        ~strcmp(h.irep, spec.representation) || ~isequal(h.irepband, spec.labels);
end
