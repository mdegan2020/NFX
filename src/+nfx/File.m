classdef File
    %FILE - A NITF file assembled from segment and metadata snapshots
    %   OBJ = FILE(header=HEADER) creates an empty file. Append ImageSegment,
    %   TextSegment, DESSegment, and permitted TRE values with the + operator.
    %   Supply required metadata, validate, and write to a filesystem path.
    %
    %   OBJ.header derives lengths, counts, and complexity from all segments.
    %   Images, texts, and DESs serialize in that order. OBJ.des also includes
    %   any derived TRE_OVERFLOW segments. OBJ.images resolves automatic
    %   display levels while preserving explicit caller choices.
    %
    %   FILE functions:
    %       plus      - Append a segment or TRE value snapshot
    %       replaceImage - Replace one image while retaining other content
    %       removeTRE - Remove a file-level logical TRE attachment
    %       validate  - Check generic NITF rules and requested profiles
    %       write     - Write validated content with destination protection
    %       read      - Read the supported NFX NITF subset with diagnostics
    %       indexImages - Prepare deferred images for repeated region reads
    %
    %   See also FileHeader, ImageSegment, TextSegment, DESSegment

    properties (Dependent)
        header % Editable metadata with current structural fields
    end
    properties (Dependent, SetAccess = private)
        images % Image snapshots with resolved display levels
        des % All DES snapshots in output order, including TRE_OVERFLOW
        tre_ids % File-level logical attachment IDs
        tre_tags % File-level logical attachment tags
        tre_records % File-level physical record snapshots
        context_complete % False until imported MIE context is bound
    end
    properties (SetAccess = private)
        texts % Text snapshots in insertion order
    end
    properties (Access = private)
        headerValue
        imageValues
        desValues
        overflowLayout = nfx.internal.emptyOverflowLayout()
        store
        contextPending = false
        contextIsBound = false
        contextDirty = false
        contextInheritance
        contextDefinitions
        readMaxPixels = flintmax
        readMaxBytes = flintmax
        readMemoryWarningBytes = 4 * 2^30
    end
    methods (Static)
        function [file, ok, status] = read(filename, options)
            %READ - Read supported file metadata with deferred image pixels
            %   FILE = nfx.File.read(FILENAME) returns all supported headers,
            %   TREs, text and DES content, without reading image payloads.
            %
            %   [FILE, OK, STATUS] also returns diagnostics. Failures return a default
            %   FILE, OK=false and a diagnostic code/message, source path,
            %   scope, segment index and zero-based byte offset.
            %
            %   ... = nfx.File.read(...,readAll=true) also retains all pixels.
            %   ... = nfx.File.read(...,readSegment=[1 2]) retains only those
            %   image segments. Specify at most one of these selections.
            %   IndexImages=true also prepares the remaining deferred images
            %   for repeated chips. This can scan compressed payloads and
            %   counts against MaxBytes. The default is false.
            %   Backend="auto" prefers an available native reader. Choose
            %   "native" to require it or "matlab" for a source-only read.
            %   Threads=4 controls native decoding. JPEG2000Backend and
            %   JPEG2000Threads override these settings for C8 images.
            %   Settings carry forward to deferred and temporary DATA reads.
            %
            %   ... = nfx.File.read(...,MaxBytes=N,MaxPixels=M) bounds bytes
            %   read and retained samples. Both default to FLINTMAX; finite
            %   caller budgets carry forward to subsequent read methods.
            %   MemoryWarningBytes defaults to 4*2^30 bytes (4 GiB). Larger
            %   estimated buffers warn and continue. Inf disables warnings.
            %   This host entry point guarantees the implemented NFX subset;
            %   it is not a general reader for all legal NITF encodings.
            %
            %   Imported MIE files have CONTEXT_COMPLETE=false until read
            %   through MIECollection.read. Their stored content is available;
            %   validation, writing and effective metadata need the collection.
            %
            %   See also readAll, readSegment, indexImages, write, MIECollection.read
            arguments
                filename
                options.MaxBytes = flintmax
                options.MaxPixels = flintmax
                options.MemoryWarningBytes = 4 * 2^30
                options.Backend
                options.Threads
                options.JPEG2000Backend
                options.JPEG2000Threads
                options.readAll = false
                options.readSegment = []
                options.IndexImages = false
            end
            [file, ok, status, used] = nfx.internal.readFile(filename, options);
            if ok && options.IndexImages && ~status.pixels_complete
                [file, ok, child] = file.prepareIndexes(1:numel(file.imageValues), ...
                    options.MaxBytes - used, options.MemoryWarningBytes);
                if ~ok
                    file = nfx.File();
                    child.metadata_complete = status.metadata_complete;
                    status = child; status.path = char(filename);
                end
            end
        end
    end
    methods (Static, Access = ?nfx.internal.FileReader)
        function obj = restoreRead(header, images, texts, des, store, ...
                pending, overflowLayout) %#codegen
            %restoreRead - Assemble independently validated imported snapshots
            obj = nfx.File(header=header); obj.contextPending = pending;
            obj.imageValues = images; obj.texts = texts; obj.desValues = des;
            obj.overflowLayout = overflowLayout;
            obj.store = store;
        end
    end
    methods (Access = {?nfx.internal.FileReader, ?nfx.internal.CollectionReader})
        function obj = readLimits(obj, maxPixels, maxBytes, memoryWarningBytes)
            %readLimits - Retain caller budgets for later explicit reads
            obj.readMaxPixels = maxPixels; obj.readMaxBytes = maxBytes;
            obj.readMemoryWarningBytes = memoryWarningBytes;
        end
        function obj = collectionLimits(obj, options)
            % Restore requested limits after a budgeted metadata-only read.
            obj = obj.readLimits(options.MaxPixels, options.MaxBytes, options.MemoryWarningBytes);
            for k = 1:numel(obj.imageValues)
                obj.imageValues(k) = obj.imageValues(k).readLimits( ...
                    options.MaxPixels, options.MaxBytes, options.MemoryWarningBytes);
            end
        end
        function template = collectionTemplate(obj)
            %collectionTemplate - Keep local metadata while the planner
            % recreates collection definitions, images and file lists.
            records = obj.store.records;
            derived = {'MIMCSA','CAMSDA','MICIDA','TMINTA','MTIMFA'};
            keepRecords = ~ismember({records.tag}, derived);
            keep = true(1, numel(obj.texts));
            for k = 1:numel(obj.texts)
                keep(k) = ~startsWith(obj.texts(k).header.textid, 'FILE');
            end
            template = nfx.File(header=obj.header);
            template.texts = obj.texts(keep);
            template.desValues = obj.desValues;
            template.overflowLayout = obj.overflowLayout;
            template.store = obj.store.retain(keepRecords, obj.store);
            template = template.readLimits(obj.readMaxPixels, obj.readMaxBytes, ...
                obj.readMemoryWarningBytes);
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
                obj (1,1) nfx.File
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
                obj (1,1) nfx.File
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
                obj (1,1) nfx.File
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
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.SECURA(), index, options.ID);
        end

        % BEGIN published TRE accessors
        function [tre, ok, status] = ATTPTA(obj, index, options) %#codegen
            %ATTPTA - Retrieve an independent editable ATTPTA value
            %   [TRE, OK, STATUS] = OBJ.ATTPTA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar ATTPTA and OK=false.
            %
            %   See also nfx.ATTPTA.deserialize, treCount
            arguments
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ATTPTA(), index, options.ID);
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
                obj (1,1) nfx.File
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
                obj (1,1) nfx.File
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
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.COMNTA(), index, options.ID);
        end

        function [tre, ok, status] = MITOCA(obj, index, options) %#codegen
            %MITOCA - Retrieve an independent editable MITOCA value
            %   [TRE, OK, STATUS] = OBJ.MITOCA(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar MITOCA and OK=false.
            %
            %   See also nfx.MITOCA.deserialize, treCount
            arguments
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.MITOCA(), index, options.ID);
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
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.MTIRPB(), index, options.ID);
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
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.PIAIMC(), index, options.ID);
        end

        function [tre, ok, status] = PIAPRD(obj, index, options) %#codegen
            %PIAPRD - Retrieve an independent editable PIAPRD value
            %   [TRE, OK, STATUS] = OBJ.PIAPRD(INDEX) selects the logical
            %   occurrence in attachment order; INDEX defaults to 1.
            %   ID=ID selects an attachment identity instead. Failure
            %   returns a default scalar PIAPRD and OK=false.
            %
            %   See also nfx.PIAPRD.deserialize, treCount
            arguments
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.PIAPRD(), index, options.ID);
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
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.PRJPSB(), index, options.ID);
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
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.RELCCA(), index, options.ID);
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
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.SYSIDA(), index, options.ID);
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
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.ENGRDA(), index, options.ID);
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
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.FCRNSA(), index, options.ID);
        end

        function [tre, ok, status] = MIMCSA(obj, index, options) %#codegen
            %MIMCSA - Retrieve an editable copy of a direct MIMCSA attachment
            %   [TRE, OK, STATUS] = OBJ.MIMCSA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.MIMCSA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar MIMCSA and OK=false.
            %
            %   See also tre, treCount, nfx.MIMCSA.deserialize
            arguments
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.MIMCSA(), index, options.ID);
        end

        function [tre, ok, status] = CSDIDA(obj, index, options) %#codegen
            %CSDIDA - Retrieve an editable copy of a direct CSDIDA attachment
            %   [TRE, OK, STATUS] = OBJ.CSDIDA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.CSDIDA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar CSDIDA and OK=false.
            %
            %   See also tre, treCount, nfx.CSDIDA.deserialize
            arguments
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CSDIDA(), index, options.ID);
        end

        function [tre, ok, status] = TMINTA(obj, index, options) %#codegen
            %TMINTA - Retrieve an editable copy of a direct TMINTA attachment
            %   [TRE, OK, STATUS] = OBJ.TMINTA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.TMINTA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar TMINTA and OK=false.
            %
            %   See also tre, treCount, nfx.TMINTA.deserialize
            arguments
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.TMINTA(), index, options.ID);
        end

        function [tre, ok, status] = CAMSDA(obj, index, options) %#codegen
            %CAMSDA - Retrieve an editable copy of a direct CAMSDA attachment
            %   [TRE, OK, STATUS] = OBJ.CAMSDA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.CAMSDA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar CAMSDA and OK=false.
            %
            %   See also tre, treCount, nfx.CAMSDA.deserialize
            arguments
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CAMSDA(), index, options.ID);
        end

        function [tre, ok, status] = MTIMFA(obj, index, options) %#codegen
            %MTIMFA - Retrieve an editable copy of a direct MTIMFA attachment
            %   [TRE, OK, STATUS] = OBJ.MTIMFA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.MTIMFA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar MTIMFA and OK=false.
            %
            %   See also tre, treCount, nfx.MTIMFA.deserialize
            arguments
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.MTIMFA(), index, options.ID);
        end

        function [tre, ok, status] = MICIDA(obj, index, options) %#codegen
            %MICIDA - Retrieve an editable copy of a direct MICIDA attachment
            %   [TRE, OK, STATUS] = OBJ.MICIDA(INDEX) selects the INDEXth
            %   logical occurrence in insertion order; INDEX defaults to 1.
            %   OBJ.MICIDA(ID=ID) selects its stable attachment identity.
            %   Failure returns a default scalar MICIDA and OK=false.
            %
            %   See also tre, treCount, nfx.MICIDA.deserialize
            arguments
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.MICIDA(), index, options.ID);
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
                obj (1,1) nfx.File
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
                obj (1,1) nfx.File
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
                obj (1,1) nfx.File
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
                obj (1,1) nfx.File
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
                obj (1,1) nfx.File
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
                obj (1,1) nfx.File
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
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [tre, ok, status] = readTRE( ...
                obj.tre_records, nfx.CONTXA(), index, options.ID);
        end

        function [count, ok, status] = treCount(obj, tag) %#codegen
            %treCount - Count direct logical TRE attachments
            %   N = OBJ.treCount(TAG) counts matching logical attachments.
            %   N = OBJ.treCount() counts all types, including continuations
            %   as one attachment. Wrapper children are inspected separately.
            %
            %   See also tre, tre_ids, tre_records
            arguments
                obj (1,1) nfx.File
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
                obj (1,1) nfx.File
                index = 1
                options.ID = []
            end
            [record, ok, status] = viewTRE( ...
                obj.tre_records, index, options.ID);
        end
    end
    methods
        function obj = File(options) %#codegen
            %FILE - Construct an empty file
            arguments
                options.header (1,1) nfx.FileHeader = nfx.FileHeader()
            end
            obj.store = nfx.internal.TREStore();
            obj.headerValue = options.header;
            obj.imageValues = nfx.ImageSegment.empty(1, 0);
            obj.texts = nfx.TextSegment.empty(1, 0);
            obj.desValues = nfx.DESSegment.empty(1, 0);
        end
        function [obj, ok, status] = indexImages(obj, indices, options)
            %INDEXIMAGES - Build optional directories without decoding pixels
            %   FILE = FILE.indexImages() prepares all deferred images.
            %   [FILE, OK, STATUS] = FILE.indexImages([2 4]) limits work to
            %   selected indices. Failure leaves the file unchanged.
            %   MaxBytes applies to the combined payload bytes inspected.
            %   MemoryWarningBytes overrides the advisory threshold.
            %
            %   See also nfx.ImageSegment.index, nfx.ImageSegment.readRegion
            arguments
                obj (1,1) nfx.File
                indices = 1:numel(obj.imageValues)
                options.MaxBytes = obj.readMaxBytes
                options.MemoryWarningBytes = obj.readMemoryWarningBytes
            end
            if ~nfx.internal.validImageSelection(indices) || ...
                    any(indices > numel(obj.imageValues)) || ...
                    ~nfx.internal.validReadLimit(options.MaxBytes) || ...
                    ~nfx.internal.validMemoryWarning(options.MemoryWarningBytes)
                ok = false; status = nfx.internal.readStatus();
                status.code = 'InvalidInput';
                status.pixels_complete = all([obj.imageValues.pixelsLoaded]);
                status.message = ['Supply distinct existing image indices, positive MaxBytes ' ...
                    'and nonnegative MemoryWarningBytes (Inf allowed).'];
            else
                [obj, ok, status] = obj.prepareIndexes(indices, options.MaxBytes, ...
                    options.MemoryWarningBytes);
            end
            status = obj.readCoverage(status);
        end
        function [obj, ok, status] = readAll(obj, options)
            %readAll - Return a file value retaining every image's pixels
            %   OBJ = readAll(OBJ) loads all deferred image segments.
            %   [OBJ, OK, STATUS] also returns diagnostics on failure.
            %   ... = readAll(...,MaxPixels=N,MaxBytes=M) bounds this read.
            %   MemoryWarningBytes overrides the retained advisory threshold.
            %   Backend and Threads override stored choices. Use
            %   JPEG2000Backend and JPEG2000Threads for C8 overrides.
            %
            %   See also readSegment, nfx.ImageSegment.read
            arguments
                obj (1,1) nfx.File
                options.MaxPixels = obj.readMaxPixels
                options.MaxBytes = obj.readMaxBytes
                options.MemoryWarningBytes = obj.readMemoryWarningBytes
                options.Backend
                options.Threads
                options.JPEG2000Backend
                options.JPEG2000Threads
            end
            args = namedargs2cell(options);
            [obj, ok, status] = obj.readSegment(1:numel(obj.imageValues), args{:});
        end
        function [obj, ok, status] = readSegment(obj, indices, options)
            %readSegment - Retain pixels for selected image segment indices
            %   OBJ = readSegment(OBJ,INDICES) returns an updated file value.
            %   [OBJ, OK, STATUS] also reports failure and leaves OBJ unchanged.
            %   Existing pixels are retained. All headers remain available.
            %   MaxPixels bounds the total retained samples after loading;
            %   MaxBytes bounds the newly read encoded image payloads.
            %   MemoryWarningBytes overrides the retained advisory threshold.
            %   Backend and Threads override stored choices. Use
            %   JPEG2000Backend and JPEG2000Threads for C8 overrides.
            %
            %   See also readAll, nfx.ImageSegment.read
            arguments
                obj (1,1) nfx.File
                indices
                options.MaxPixels = obj.readMaxPixels
                options.MaxBytes = obj.readMaxBytes
                options.MemoryWarningBytes = obj.readMemoryWarningBytes
                options.Backend
                options.Threads
                options.JPEG2000Backend
                options.JPEG2000Threads
            end
            [candidate, ok, status] = obj.loadSelection(indices, options);
            if ok
                [status, report] = candidate.readCoverage(nfx.internal.readStatus());
                if report.valid
                    obj = candidate;
                    return
                end
                ok = false;
                status.code = 'MalformedFile';
                status.message = report.issues(1).message;
            end
            % A failed selection commits no images, even if some decoded.
            status = obj.readCoverage(status);
        end
        function value = get.header(obj) %#codegen
            %get.header - Derive structural metadata for the complete file
            [value, ~] = layout(obj);
        end
        function obj = set.header(obj, value) %#codegen
            %set.header - Replace editable file metadata
            arguments
                obj (1,1) nfx.File
                value (1,1) nfx.FileHeader
            end
            obj.headerValue = value;
            obj.contextDirty = obj.contextIsBound;
        end
        function value = get.images(obj) %#codegen
            %get.images - Assign unused levels to images with automatic IDs
            value = obj.imageValues;
            used = zeros(1, numel(value));
            for k = 1:numel(value), used(k) = explicitLevel(value(k)); end
            next = 1;
            for k = 1:numel(value)
                if isnan(used(k))
                    while any(used == next), next = next+1; end
                    value(k) = resolveLevel(value(k), next);
                    used(k) = next;
                    next = next+1;
                end
            end
        end
        function value = get.des(obj) %#codegen
            %get.des - Return the DESs in their final file order
            [~, plan] = layout(obj);
            value = plan.des;
        end
        function value = get.tre_ids(obj) %#codegen
            %get.tre_ids - Return logical file-header attachment IDs
            value = obj.store.ids;
        end
        function value = get.tre_tags(obj) %#codegen
            %get.tre_tags - Return logical file-header attachment tags
            value = obj.store.tags;
        end
        function value = get.tre_records(obj) %#codegen
            %get.tre_records - Return physical file-header snapshots
            value = obj.store.records;
        end
        function obj = plus(obj, item) %#codegen
            %PLUS - Append a segment or permitted file-header TRE snapshot
            %   OBJ = OBJ + ITEM captures ITEM by value. Later edits to ITEM
            %   leave OBJ unchanged. Each segment type retains insertion order.
            arguments
                obj (1,1) nfx.File
                item (1,1)
            end
            obj.contextDirty = obj.contextIsBound;
            if isa(item, 'nfx.ImageSegment')
                if numel(obj.imageValues) >= 999
                    error('nfx:ImageCount', 'NITF permits at most 999 image segments.');
                end
                obj.imageValues(end+1) = item;
            elseif isa(item, 'nfx.TextSegment')
                if numel(obj.texts) >= 999
                    error('nfx:TextCount', 'NITF permits at most 999 text segments.');
                end
                obj.texts(end+1) = item;
            elseif isa(item, 'nfx.SensorDES') || isa(item, 'nfx.DESSegment')
                if isa(item, 'nfx.SensorDES'), item = segment(item); end
                if strcmp(item.header.desid, 'TRE_OVERFLOW')
                    error('nfx:DerivedOverflow', 'Attach TREs to their owner; File derives overflow DESs.');
                end
                if numel(obj.desValues) >= 999
                    error('nfx:DESCount', 'NITF permits at most 999 DES segments.');
                end
                obj.desValues(end+1) = item;
            elseif isa(item, 'nfx.TRE')
                obj.store = obj.store.attach(item, 'file');
            else
                error('nfx:SegmentType', 'Append an NFX image, text, DES, or supported TRE.');
            end
        end
        function obj = replaceImage(obj, index, image) %#codegen
            %replaceImage - Replace one image snapshot in its existing slot
            %   OBJ = replaceImage(OBJ, INDEX, IMAGE) retains every other
            %   image, text, DES and file-level TRE. IMAGE is copied by value.
            %   Validate the resulting file before writing. For inherited
            %   MIE metadata, edit the collection and replan instead.
            %
            %   See also images, plus, MIECollection.plan
            arguments
                obj (1,1) nfx.File
                index {mustBeMetadata(index,1,999,1), mustBeFinite}
                image (1,1) nfx.ImageSegment
            end
            if index > numel(obj.imageValues)
                error('nfx:ImageIndex', 'Select an existing image segment.');
            end
            obj.imageValues(index) = image;
            obj.contextDirty = obj.contextIsBound;
        end
        function obj = removeTRE(obj, id) %#codegen
            %removeTRE - Remove a file-header logical attachment by ID
            arguments
                obj (1,1) nfx.File
                id {mustBeMetadata(id, 1, 9007199254740991, 1), mustBeFinite}
            end
            obj.store = obj.store.remove(id);
            obj.contextDirty = obj.contextIsBound;
        end
        function report = validate(obj, options) %#codegen
            %VALIDATE - Check all segments and their file-level relationships
            %   REPORT = VALIDATE(OBJ) checks the generic NITF container.
            %   SNIP_COMPLIANT=true checks the supported airborne,
            %   nonrectified MSI case with supplied RSM or ECF GLAS metadata.
            %   These checks do not establish scientific accuracy or certify
            %   a product. Unsupported profile paths produce explicit errors.
            %   Unknown TREs produce warnings and COMPLETE=false. Their
            %   affected model relationships remain unverified; ordinary
            %   writing preserves these opaque records. SNIP rejects them.
            arguments
                obj (1,1) nfx.File
                options.SNIP_COMPLIANT (1,1) {mustBeA(options.SNIP_COMPLIANT, 'logical')} = false
            end
            report = validateCore(obj, options.SNIP_COMPLIANT, true);
        end
        function value = get.context_complete(obj) %#codegen
            %get.context_complete - Identify unresolved imported contexts
            value = ~obj.contextPending && ~obj.contextDirty;
        end
        function [records,fileRecords] = effectiveTREs(obj,imageIndex,frameIndex) %#codegen
            %effectiveTREs - Inspect effective image metadata in physical order
            %   RECORDS = effectiveTREs(OBJ,IMAGEINDEX,FRAMEINDEX) returns
            %   snapshots selected by wrappers and scalar override precedence.
            %   Augment and partial-override records retain their wire order.
            %   BYTE_OFFSET is zero based. FILE_INDEX is zero for this file,
            %   or the source index in a captured MIECollection plan.
            %   [RECORDS,FILERECORDS] also returns effective file-header TREs.
            arguments
                obj (1,1) nfx.File
                imageIndex {mustBeMetadata(imageIndex,1,999,1),mustBeFinite}
                frameIndex {mustBeMetadata(frameIndex,1,4294967295,1),mustBeFinite} = 1
            end
            if obj.contextPending, error('nfx:CollectionContextRequired','Use MIECollection.read to resolve inherited metadata.'); end
            if obj.contextDirty, error('nfx:CollectionContextChanged','Replan inherited metadata from the source collection.'); end
            [h,plan] = layout(obj);
            if imageIndex > numel(plan.images) || frameIndex > plan.images(imageIndex).number_frames
                error('nfx:ContextBounds','Select an existing image and frame.');
            end
            [contexts,report] = resolveContexts(obj,h,plan);
            requireValid(report);
            selected = find([contexts.image] == imageIndex & [contexts.first] <= frameIndex & [contexts.last] >= frameIndex,1);
            records = contexts(selected).records; fileRecords = contexts(selected).file_records;
        end
        function write(obj, filename, options) %#codegen
            %WRITE - Write a validated file with destination protection
            %   WRITE(OBJ,FILENAME) writes to a new filesystem path. Deferred
            %   images are decoded, validated and released one at a time.
            %   MaxPixels limits each decode. MaxBytes limits the sum of
            %   deferred input payloads. MemoryWarningBytes is advisory.
            %   The defaults are inherited from the file read.
            %
            %   WRITE(...,PassThrough=true) checks storage structure and
            %   copies unchanged deferred payloads without checking entropy
            %   or sample values. Loaded images still use ordinary encoding.
            %   Use the default mode after changing pixel interpretation.
            %
            %   WRITE(...,Overwrite=true) permits replacing an existing file
            %   after complete output has been prepared in the same folder.
            %
            %   WRITE(...,SNIP_COMPLIANT=true) also enforces the supported
            %   spectral profile and matches FTITLE to the filename prefix.
            %   This requires the default full validation mode.
            arguments
                obj (1,1) nfx.File
                filename {mustBeTextScalar, mustBeNonempty}
                options.Overwrite (1,1) {mustBeA(options.Overwrite, 'logical')} = false
                options.SNIP_COMPLIANT (1,1) {mustBeA(options.SNIP_COMPLIANT, 'logical')} = false
                options.PassThrough (1,1) {mustBeA(options.PassThrough, 'logical')} = false
                options.MaxPixels = obj.readMaxPixels
                options.MaxBytes = obj.readMaxBytes
                options.MemoryWarningBytes = obj.readMemoryWarningBytes
            end
            if options.SNIP_COMPLIANT && options.PassThrough
                error('nfx:PassThrough', 'SNIP validation requires a full pixel check.');
            end
            [layoutHeader, plan] = layout(obj);
            automatic = false;
            if coder.target('MATLAB')
                [automatic, options.MemoryWarningBytes] = ...
                    obj.planWrite(layoutHeader, plan.images, options);
            else
                for k = 1:numel(plan.images)
                    if hasDeferredPixels(plan.images(k))
                        error('nfx:DeferredPixels', 'Load pixels before writing from generated code.');
                    end
                end
            end
            % Explicit ABPP and all other metadata are known before opening
            % the output. Automatic precision needs decoded image statistics.
            if ~automatic
                requireValid(validateCore(obj, options.SNIP_COMPLIANT, true, true));
            end
            destination = char(filename);
            if options.SNIP_COMPLIANT
                [~,prefix,extension] = fileparts(destination);
                if ~strcmp(prefix,strtrim(char(obj.headerValue.ftitle))) || ~strcmpi(extension,'.ntf')
                    error('nfx:SNIPFilename','SNIP FTITLE must equal the destination filename prefix and use .ntf.');
                end
            end
            if isempty(destination) || any(destination == '*') || ...
                    any(destination == '?') || any(destination == char(0)) || ...
                    contains(destination, '://') || isfolder(destination)
                error('nfx:Destination', 'Supply a local filename, without wildcards or a directory target.');
            end
            if isfile(destination) && ~options.Overwrite
                error('nfx:Exists', 'Destination exists; use Overwrite=true to replace it.');
            end
            folder = fileparts(destination);
            if isempty(folder), folder = pwd; end
            if ~isfolder(folder)
                error('nfx:Destination', 'The destination folder does not exist.');
            end
            fileHeader = bytes(layoutHeader);
            textHeaders = repmat(struct('data', zeros(1,0,'uint8')), 1, numel(obj.texts));
            for k = 1:numel(obj.texts)
                textHeaders(k).data = subheader(obj.texts(k), plan.textAreas(k).data, plan.textOverflow(k));
            end
            desHeaders = repmat(struct('data', zeros(1,0,'uint8')), 1, numel(plan.des));
            for k = 1:numel(plan.des), desHeaders(k).data = bytes(plan.des(k).header); end
            temporary = [tempname(folder) '.nfx-part'];
            cleanup = onCleanup(@() discardTemporary(temporary));
            writeTemporary(obj, temporary, layoutHeader, fileHeader, plan, ...
                textHeaders, desHeaders, options, automatic);
            if coder.target('MATLAB')
                obj.checkSources();
            end
            publishTemporary(temporary, destination, options.Overwrite);
            clear cleanup
        end
    end
    methods (Hidden)
        function headers = storedSubheaders(obj)
            %storedSubheaders - Serialize owner headers for reader comparison
            [~, plan] = layout(obj);
            item = struct('data', zeros(1, 0, 'uint8'));
            headers = repmat(item, 1, numel(plan.images) + numel(obj.texts));
            for k = 1:numel(plan.images)
                headers(k).data = subheader(plan.images(k), ...
                    plan.imageAreas(k).data, plan.imageOverflow(k), ...
                    plan.imageUserAreas(k).data, plan.imageUserOverflow(k));
            end
            for k = 1:numel(obj.texts)
                headers(numel(plan.images) + k).data = subheader( ...
                    obj.texts(k), plan.textAreas(k).data, plan.textOverflow(k));
            end
        end
        function [nodes,catalog] = contextState(obj) %#codegen
            %contextState - Expose immutable metadata for collection preflight
            [h,plan] = layout(obj); nodes = contextNodes(contextAreas(h,plan));
            catalog = contextCatalog(nodes,plan.images);
        end
    end
    methods (Access = ?nfx.MIECollection)
        function obj = restoreTRELayout(obj, hint) %#codegen
            %restoreTRELayout - Reunite derived records with their owners
            if nargin < 2
                obj.store = obj.store.restoreLayout();
                return
            end
            % Pre-M11 MAT collections stored placement by filename.
            obj.store = obj.store.restoreLayout(hint.file);
            for k = 1:min(numel(obj.imageValues), numel(hint.images))
                obj.imageValues(k) = restoreTRELayout( ...
                    obj.imageValues(k), hint.images(k));
            end
        end
        function obj = bindContext(obj,input) %#codegen
            %bindContext - Capture validated collection catalogs by value
            obj.contextInheritance = input.nodes; obj.contextDefinitions = input.catalog;
            obj.contextIsBound = true; obj.contextDirty = false; obj.contextPending = false;
        end
        function checkSources(obj)
            %checkSources - Confirm earlier inputs still match after writing
            for k = 1:numel(obj.imageValues)
                image = obj.imageValues(k);
                if image.hasDeferredPixels(), image.checkSource(); end
            end
        end
    end
    methods (Access = ?nfx.internal.FileReader)
        function report = validateReadStructure(obj) %#codegen
            %validateReadStructure - Check stored content before context binding
            report = validateCore(obj, false, false);
        end
    end
    methods (Access = private)
        function [status, report] = readCoverage(obj, status)
            % Keep the failure location and report completeness of this file.
            report = validateCore(obj, false, ~obj.contextPending);
            status.metadata_complete = nfx.internal.metadataComplete(report);
            status.context_complete = obj.context_complete;
            status.pixels_complete = all([obj.imageValues.pixelsLoaded]);
        end
        function [obj, ok, status] = loadSelection(obj, indices, options)
            % Work on a candidate value until all requested images succeed.
            status = nfx.internal.readStatus(); ok = false;
            [~, validDecoder] = nfx.internal.readerOptions(options);
            if ~nfx.internal.validImageSelection(indices) || ...
                    any(indices > numel(obj.imageValues)) || ...
                    ~nfx.internal.validReadLimit(options.MaxPixels) || ...
                    ~nfx.internal.validReadLimit(options.MaxBytes) || ...
                    ~nfx.internal.validMemoryWarning(options.MemoryWarningBytes) || ...
                    ~validDecoder
                status.code = 'InvalidInput';
                status.message = ['Supply existing distinct image indices, positive read limits, ' ...
                    'nonnegative MemoryWarningBytes (Inf allowed), and valid decoder options.'];
                return
            end
            decoders = repmat(nfx.internal.readerDefaults(), 1, numel(obj.imageValues));
            for k = indices
                decoders(k) = obj.imageValues(k).readDecoder(options);
            end
            [retained, workspace, samples, encoded, groups] = ...
                nfx.internal.imageReadMemory(obj.imageValues, indices, decoders);
            if samples > options.MaxPixels || encoded > options.MaxBytes
                status.code = 'ResourceLimit';
                status.message = sprintf(['Selected read retains %.0f samples (MaxPixels %.0f) ' ...
                    'and loads %.0f encoded bytes (MaxBytes %.0f).'], ...
                    samples, options.MaxPixels, encoded, options.MaxBytes); return
            end
            if encoded > 0
                metadata = obj.header.fl - sum([obj.imageValues.li]);
                nfx.internal.warnMemory(retained + workspace + 2 * metadata, ...
                    options.MemoryWarningBytes);
            end
            % Each deferred image owns its decoder preferences, including
            % when assembled from a different file. Forward explicit choices.
            options.MemoryWarningBytes = Inf;
            args = namedargs2cell(options);
            for g = 1:numel(groups)
                selected = groups{g};
                k = selected(1);
                if isscalar(selected)
                    [loaded, ok, status] = obj.imageValues(k).read(args{:});
                    if ~ok, status.index = k; return; end
                else
                    [loaded, ok, status] = obj.imageValues(selected).readWavelets( ...
                        options, decoders(k).jpeg2000Threads);
                    if ~ok, status.index = selected(status.index); return; end
                end
                obj.imageValues(selected) = loaded;
            end
            ok = true;
        end
        function [obj, ok, status] = prepareIndexes(obj, indices, budget, threshold)
            % Commit only after the complete selection succeeds.
            status = nfx.internal.readStatus();
            status.context_complete = obj.context_complete;
            status.pixels_complete = all([obj.imageValues.pixelsLoaded]);
            candidate = obj.imageValues;
            if isfinite(threshold) && ~isempty(indices)
                metadata = obj.header.fl - sum([candidate.li]);
                stored = nfx.internal.imageReadMemory(candidate, []);
                for k = 1:numel(candidate)
                    stored = stored + candidate(k).indexBytes();
                end
                threshold = max(0, threshold - stored - 2 * metadata);
            end
            ok = true;
            for k = indices
                [image, ok, child, used, retained] = ...
                    candidate(k).prepareIndex(budget, threshold);
                if ~ok
                    status = child; status.index = k;
                    status.context_complete = obj.context_complete;
                    return
                end
                candidate(k) = image;
                budget = budget - used;
                threshold = max(0, threshold - retained);
            end
            obj.imageValues = candidate;
        end
        function [automatic, threshold] = planWrite(~, h, images, options)
            %planWrite - Budget input separately from the edited output grid
            if ~nfx.internal.validReadLimit(options.MaxPixels) || ...
                    ~nfx.internal.validReadLimit(options.MaxBytes) || ...
                    ~nfx.internal.validMemoryWarning(options.MemoryWarningBytes)
                error('nfx:Invalid', ['Use positive integer MaxPixels and MaxBytes and a ' ...
                    'nonnegative MemoryWarningBytes (Inf allowed).']);
            end
            threshold = options.MemoryWarningBytes;
            automatic = false; total = 0; peak = 0;
            retained = 2 * (h.fl - sum(h.li)) + nfx.internal.imageReadMemory(images, []);
            for k = 1:numel(images)
                image = images(k);
                if ~image.hasDeferredPixels(), continue; end
                retained = retained + image.indexBytes();
                total = total + image.sourceBytes();
                if total > options.MaxBytes
                    error('nfx:ReadPixels', 'ResourceLimit: Deferred payloads exceed MaxBytes.');
                end
                if options.PassThrough
                    image.verifyCopyLayout();
                else
                    automatic = automatic || image.header.automaticPrecision();
                    [native, workspace, samples] = nfx.internal.imageReadMemory( ...
                        image, 1, image.readDecoder(struct()));
                    if samples > options.MaxPixels
                        error('nfx:ReadPixels', 'ResourceLimit: Image %d exceeds MaxPixels.', k);
                    end
                    block = image.header.nppbh * image.header.nppbv * ceil(image.header.nbpp / 8);
                    peak = max(peak, native + max(workspace, 2 * block));
                end
            end
            if total > 0
                if nfx.internal.warnMemory(retained + peak, threshold)
                    threshold = Inf;
                else
                    threshold = threshold - retained;
                end
            end
        end

        function report = validateCore(obj, snip, resolve, writing) %#codegen
            if nargin < 4, writing = false; end
            [h, plan] = layout(obj);
            report = newReport('NITF 2.1');
            report = mergeReport(report, unknownTREReport(obj.store.records), 'tre_records.');
            report = mergeReport(report, validate(h), 'header.');
            report = addIssue(report,obj.contextDirty,'CollectionContextChanged','collection', ...
                'Edit the source collection and replan after changing a file with inherited collection metadata.', ...
                'NFX collection snapshot integrity');
            reference = 'JBP 2025.1, 5.11 and 5.14';
            report = addIssue(report, h.numi+h.numt+h.numdes == 0, 'SegmentCount', ...
                'images/texts/des', 'Attach at least one data segment.', reference);
            levels = zeros(1, h.numi);
            for k = 1:h.numi
                levels(k) = plan.images(k).header.idlvl;
                report = mergeReport(report, validateStructure(plan.images(k)), sprintf('images(%d).', k));
            end
            if resolve
                report = addIssue(report,obj.contextPending,'CollectionContextRequired','collection', ...
                    'Read the complete MIE collection before resolving inherited metadata.', ...
                    'NFX collection read contract');
                [contexts,child] = resolveContexts(obj,h,plan);
                report = mergeReport(report,child,'');
                if child.valid
                    report = mergeReport(report,contextImageReport(contexts,plan.images,snip),'');
                    report = mergeReport(report, supportFileReport( ...
                        contexts, plan.images, plan.positions), '');
                    for c = 1:numel(contexts)
                        report = mergeReport(report, geoOwnerReport( ...
                            contexts(c).file_records, ...
                            nfx.internal.emptyTRERecords()), ...
                            sprintf('contexts(%d).file.', c));
                        report = mergeReport(report, geoOwnerReport( ...
                            contexts(c).records, contexts(c).file_records), ...
                            sprintf('contexts(%d).', c));
                    end
                    for c = 1:numel(contexts)
                        coverage = unknownTREReport(contexts(c).file_records);
                        report = mergeReport(report, coverage, '');
                        if hasUnknownTRE(coverage), continue; end
                        report = mergeReport(report,glasHeaderContextReport(contexts(c).file_records,plan.des), ...
                            sprintf('contexts(%.0f).file.',c));
                    end
                    views = contextViews(contexts,plan.images);
                    positions = plan.positions([contexts.image],:);
                    knownModels = ~hasUnknownTRE(report);
                    if knownModels
                        report = mergeReport(report,rsmFileReport(views,positions),'rsm.');
                    end
                    report = mergeReport(report,glasFileReport( ...
                        obj.store.records,views,plan.des,positions, ...
                        knownModels),'glas.');
                end
            end
            report = addIssue(report, numel(unique(levels)) ~= numel(levels), 'DisplayLevel', ...
                'images.header.idlvl', 'Display levels must be unique across all images.', reference);
            for k = 1:h.numi
                parent = plan.images(k).header.ialvl;
                report = mergeReport(report, layerEncodingReport(plan.images(k), obj.store.records), ...
                    sprintf('images(%d).', k));
                timing = plan.images(k).tre_records;
                for j = find(strcmp({timing.tag},'MTIMSA'))
                    report = addIssue(report,str2double(char(timing(j).payload(1:3))) ~= k, ...
                        'MotionSegmentIndex',sprintf('images(%d).MTIMSA',k), ...
                        'MTIMSA image index must identify its owning segment.', ...
                        'NGA.STND.0044 1.3.3, 6.9.2.3');
                end
                report = addIssue(report, parent ~= 0 && ~any(levels == parent), ...
                    'DisplayAttachment', sprintf('images(%d).header.ialvl', k), ...
                    'Attachment level must identify an image in this file.', reference);
                report = addIssue(report, any(plan.positions(k,:) < 0), 'DisplayLocation', ...
                    sprintf('images(%d).header.iloc', k), ...
                    'The absolute image position must remain in the nonnegative CCS quadrant.', ...
                    'JBP 2025.1, 4.5.2 requirements 008 and 009');
                im = plan.images(k).header;
                report = addIssue(report,h.clevel >= 51 && ...
                    (max(plan.positions(k,:)+[im.nrows im.ncols]) > 99999999 || ...
                    min(im.nrows,im.ncols) > 65536 || plan.images(k).number_bands > 999), ...
                    'MotionComplexity',sprintf('images(%d)',k), ...
                    'The image exceeds the supported MIE complexity-level limits.', ...
                    'NGA.STND.0044 1.3.3, Table 15');
            end
            for k = 1:h.numt
                report = mergeReport(report, validate(obj.texts(k)), sprintf('texts(%d).', k));
                parent = obj.texts(k).header.txtalvl;
                report = addIssue(report, parent ~= 0 && ~any(levels == parent), ...
                    'TextAttachment', sprintf('texts(%d).header.txtalvl', k), ...
                    'Text attachment must identify an image in this file or be zero.', reference);
            end
            for k = 1:h.numdes
                report = mergeReport(report, validate(plan.des(k)), sprintf('des(%d).', k));
            end
            report = mergeReport(report, geoOwnerReport( ...
                obj.store.records, nfx.internal.emptyTRERecords()), 'file.');
            report = mergeReport(report, securityFileReport( ...
                obj.store.records, plan.images, obj.texts, h), '');
            if snip
                % Only a strict write can discharge deferred pixel checks
                % during emission. Other warnings still preclude SNIP.
                complete = report.complete || (writing && nfx.internal.metadataComplete(report));
                report = addIssue(report, ~complete, 'IncompleteMetadata', ...
                    'tre_records', 'Unverified metadata prevents complete profile validation.', ...
                    'NFX supported SNIP scope');
                report.scope = 'NITF 2.1 + SNIP 1.2 CN1 airborne nonrectified MSI';
                if report.valid
                    report = mergeReport(report,snipReport(h,plan.images,obj.texts,obj.store.records,plan.des),'');
                end
            end
        end
        function [contexts,report] = resolveContexts(obj,header,plan) %#codegen
            %resolveContexts - Combine local bytes with captured foreign scopes
            nodes = contextNodes(contextAreas(header,plan));
            if obj.contextIsBound
                inherited = obj.contextInheritance; count = numel(nodes);
                for k = 1:numel(inherited)
                    if inherited(k).parent > 0, inherited(k).parent = inherited(k).parent+count; end
                end
                [contexts,report] = frameContexts([nodes inherited],plan.images,obj.contextDefinitions);
            else
                [contexts,report] = frameContexts(nodes,plan.images);
            end
        end
        function [h, plan] = layout(obj) %#codegen
            %LAYOUT - Derive area placement and lengths without serializing pixels
            h = obj.headerValue;
            plan.images = obj.images;
            plan.positions = displayPositions(plan.images);
            plan.des = obj.desValues;
            h.numi = numel(plan.images);
            h.numt = numel(obj.texts);
            plan.imageAreas = repmat(struct('data', zeros(1,0,'uint8')), 1, h.numi);
            plan.imageUserAreas = repmat(struct('data', zeros(1,0,'uint8')), 1, h.numi);
            plan.textAreas = repmat(struct('data', zeros(1,0,'uint8')), 1, h.numt);
            plan.imageOverflow = zeros(1, h.numi);
            plan.imageUserOverflow = zeros(1, h.numi);
            plan.textOverflow = zeros(1, h.numt);
            [h.xhd, h.udhd, excess, overflowUser] = obj.store.modelAreas(99985);
            h.xhdlofl = 0; h.udhofl = 0;
            if ~isempty(excess)
                markings = obj.store.overflowMarkings;
                if overflowUser
                    plan.des(end+1) = nfx.DESSegment.overflow(excess, 'UDHD', 0, markings);
                    h.udhofl = numel(plan.des);
                else
                    plan.des(end+1) = nfx.DESSegment.overflow(excess, 'XHD', 0, markings);
                    h.xhdlofl = numel(plan.des);
                end
            end
            plan.fileExtended = h.xhd; plan.fileUser = h.udhd;
            plan.fileExtendedPresent = ~isempty(h.xhd) || h.xhdlofl ~= 0;
            h.lish = zeros(1, h.numi);
            h.li = zeros(1, h.numi);
            for k = 1:h.numi
                [plan.imageAreas(k).data, plan.imageUserAreas(k).data, ...
                    excess, overflowUser, markings] = areas(plan.images(k));
                if ~isempty(excess)
                    if overflowUser
                        plan.des(end+1) = nfx.DESSegment.overflow(excess, 'UDID', k, markings);
                        plan.imageUserOverflow(k) = numel(plan.des);
                    else
                        plan.des(end+1) = nfx.DESSegment.overflow(excess, 'IXSHD', k, markings);
                        plan.imageOverflow(k) = numel(plan.des);
                    end
                end
                h.lish(k) = plan.images(k).lish;
                h.li(k) = plan.images(k).li;
            end
            h.ltsh = zeros(1, h.numt);
            h.lt = zeros(1, h.numt);
            for k = 1:h.numt
                [plan.textAreas(k).data, excess, markings] = areas(obj.texts(k));
                if ~isempty(excess)
                    plan.des(end+1) = nfx.DESSegment.overflow(excess, 'TXSHD', k, markings);
                    plan.textOverflow(k) = numel(plan.des);
                end
                h.ltsh(k) = obj.texts(k).ltsh;
                h.lt(k) = obj.texts(k).lt;
            end
            if ~isempty(obj.overflowLayout)
                [h, plan] = placeOverflow(h, plan, obj.overflowLayout, ...
                    numel(obj.desValues));
            end
            h.numdes = numel(plan.des);
            h.ldsh = zeros(1, h.numdes);
            h.ld = zeros(1, h.numdes);
            for k = 1:h.numdes
                h.ldsh(k) = plan.des(k).ldsh;
                h.ld(k) = plan.des(k).ld;
            end
            h.hl = 388+16*h.numi+9*h.numt+13*h.numdes+numel(h.xhd)+numel(h.udhd)+ ...
                3*(~isempty(h.xhd) || h.xhdlofl ~= 0)+3*(~isempty(h.udhd) || h.udhofl ~= 0);
            h.fl = h.hl+sum(h.lish)+sum(h.li)+sum(h.ltsh)+sum(h.lt)+sum(h.ldsh)+sum(h.ld);
            h.clevel = complexity(h, plan.images, plan.positions);
        end
        function writeTemporary(obj, filename, h, fileHeader, plan, ...
                textHeaders, desHeaders, options, automatic) %#codegen
            %writeTemporary - Close output before publication, including on errors
            output = nfx.internal.OutputFile(filename);
            cleanup = onCleanup(@() delete(output));
            fid = output.id;
            count = writeBytes(fid, fileHeader);
            for k = 1:numel(plan.images)
                image = plan.images(k);
                deferred = hasDeferredPixels(image);
                if coder.target('MATLAB') && deferred && ~options.PassThrough
                    [used, abpp] = image.writeDeferred(fid, plan, k, options);
                    if automatic, obj.imageValues(k).header.abpp = abpp; end
                else
                    raw = image.subheader(plan.imageAreas(k).data, plan.imageOverflow(k), ...
                        plan.imageUserAreas(k).data, plan.imageUserOverflow(k));
                    used = writeBytes(fid, raw);
                    if coder.target('MATLAB') && deferred
                        used = used + image.copyPixels(fid, options.MemoryWarningBytes);
                    else
                        used = used + writePixels(image, fid);
                    end
                end
                if used ~= h.lish(k) + h.li(k)
                    error('nfx:WriteFailed', 'Image %d length disagrees with the output plan.', k);
                end
                count = count + used;
            end
            if coder.target('MATLAB') && automatic
                requireValid(validateCore(obj, options.SNIP_COMPLIANT, true, true));
            end
            for k = 1:numel(obj.texts)
                count = count + writeBytes(fid, textHeaders(k).data);
                count = count + writeBytes(fid, uint8(obj.texts(k).data));
            end
            for k = 1:numel(plan.des)
                count = count + writeBytes(fid, desHeaders(k).data);
                count = count + writeBytes(fid, plan.des(k).data);
            end
            if count ~= h.fl || ftell(fid) ~= h.fl
                error('nfx:WriteFailed', 'Output length does not match the calculated file length.');
            end
            closeStatus = close(output);
            if closeStatus ~= 0
                error('nfx:WriteFailed', 'The filesystem could not close the completed output.');
            end
            clear cleanup
        end
    end
end

function [h, plan] = placeOverflow(h, plan, layout, explicit) %#codegen
    % Restore the imported DES order after deriving all owner pointers.
    % Removing an overflow collapses its slot. New segments follow the
    % surviving imports in their normal insertion order.
    count = numel(plan.des);
    order = zeros(1, count);
    placed = false(1, count);
    removed = 0;
    for k = 1:numel(layout)
        hint = layout(k);
        index = 0;
        switch hint.owner
            % At most one overflow per owner. Repacking may switch from
            % the user area to the extended area or vice versa.
            case {'XHD', 'UDHD'}
                index = max(h.xhdlofl, h.udhofl);
            case {'IXSHD', 'UDID'}
                if hint.item <= h.numi
                    index = max(plan.imageOverflow(hint.item), ...
                        plan.imageUserOverflow(hint.item));
                end
            case 'TXSHD'
                if hint.item <= h.numt, index = plan.textOverflow(hint.item); end
        end
        if index == 0
            removed = removed + 1;
            continue
        end
        % The original slot followed (index - k) explicit segments.
        slot = min(hint.index - k, explicit) + k - removed;
        order(slot) = index;
        placed(index) = true;
    end
    order(order == 0) = find(~placed);
    plan.des = plan.des(order);
    % A zero pointer stays zero. Positive pointers follow their new DESs.
    remap = zeros(1, count + 1);
    remap(1 + order) = 1:count;
    h.xhdlofl = remap(1 + h.xhdlofl);
    h.udhofl = remap(1 + h.udhofl);
    plan.imageOverflow = remap(1 + plan.imageOverflow);
    plan.imageUserOverflow = remap(1 + plan.imageUserOverflow);
    plan.textOverflow = remap(1 + plan.textOverflow);
end

function positions = displayPositions(images) %#codegen
    %displayPositions - Resolve cumulative offsets with bounded parent traversal
    positions = zeros(numel(images), 2);
    levels = zeros(1, numel(images));
    for k = 1:numel(images), levels(k) = images(k).header.idlvl; end
    for k = 1:numel(images)
        positions(k,:) = images(k).header.iloc(:).';
        parent = images(k).header.ialvl;
        for depth = 1:numel(images)
            index = find(levels == parent, 1);
            if parent == 0 || isempty(index), break; end
            positions(k,:) = positions(k,:)+images(index).header.iloc(:).';
            parent = images(index).header.ialvl;
        end
    end
end

function value = complexity(h, images, positions) %#codegen
    %complexity - Account for all imagery, composite placement and segment counts
    value = 3;
    upper = [0 0];
    for k = 1:numel(images)
        im = images(k).header;
        upper = max(upper, positions(k,:)+[im.nrows im.ncols]);
        bands = images(k).number_bands;
        if max(im.nppbh, im.nppbv) > 2048 || bands > 9, value = max(value, 5); end
        if bands > 255 || (strcmp(im.irep, 'RGB') && im.nbpp > 8), value = max(value, 7); end
        if bands > 999, value = 9; end
    end
    extent = max(upper);
    if extent > 2048 || h.numi > 20 || h.fl >= 52428800, value = max(value, 5); end
    if extent > 8192 || h.numdes > 10 || h.fl >= 1073741824, value = max(value, 6); end
    if extent > 65536 || h.numdes > 50 || h.fl >= 2147483648, value = max(value, 7); end
    if h.numi > 100 || h.numt > 32 || h.numdes > 100 || h.fl >= 10737418240, value = 9; end
    frames = zeros(1,numel(images));
    for k = 1:numel(images), frames(k) = images(k).number_frames; end
    if any(frames > 1), value = motionComplexity(h,images,positions); end
end

function value = motionComplexity(header,images,positions) %#codegen
    %motionComplexity - Apply current MIE Table 15 to the complete file
    value = 51;
    if header.fl > 214748364800, value = 54; end
    if header.fl > 429496729600, value = 57; end
    for k = 1:numel(images)
        h = images(k).header; extent = max(positions(k,:)+[h.nrows h.ncols]);
        dimensions = [h.nrows h.ncols]; bands = images(k).number_bands;
        if extent > 8192 || max(dimensions) > 8192 || bands > 9, value = max(value,54); end
        if extent > 65536 || max(dimensions) > 65536 || min(dimensions) > 32768 || bands > 255
            value = 57;
        end
    end
end

function discardTemporary(filename) %#codegen
    %discardTemporary - Remove only an unfinished temporary output
    if isfile(filename), delete(filename); end
end
