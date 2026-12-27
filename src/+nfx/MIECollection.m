classdef MIECollection
    %MIECollection - Assemble original-resolution motion imagery files
    %   OBJ = MIECollection(base_name=NAME,header=HEADER,layers=LAYERS,
    %   camera_sets=SETS,camera_ids=IDS,intervals=INTERVALS) supplies collection
    %   definitions using MIMCSA, CAMSDA, MICIDA and TMINTA value arrays.
    %   Append MotionBlock values with +, or supply BLOCKS at construction.
    %
    %   PLAN(OBJ) returns named NITF File values for inspection. Counts,
    %   camera-to-segment references, file groups and manifest text derive
    %   from the complete collection. WRITE(OBJ,FOLDER) preflights every file
    %   before publication and writes the manifest last.
    %
    %   FILE_TEMPLATES is a row struct array with CAMERA_SET_INDEX,
    %   TIME_INTERVAL_INDEX and FILE fields. Each FILE supplies a complete
    %   header and optional TRE/text/DES snapshots, without image segments
    %   or collection-definition TREs. Unspecified groups use HEADER.
    %   MANIFEST_TEMPLATE optionally supplies one File for manifest metadata.
    %
    %   QUICKLOOKS contains supplied still images with MTIMSA associations
    %   and selection comments. All are copied into the generated manifest.
    %   Set MANIFEST_MTIMFA=true to include every block mapping there too.
    %
    %   NC temporal blocks and single-frame C8 snapshots preserve uint8 or
    %   uint16 pixels and supplied metadata. Compress images explicitly with
    %   ImageSegment.compress before assembly. Planning performs no encoding,
    %   resampling or sensor-model evaluation.
    %
    %   See also MotionBlock, File, MTIMSA

    properties
        base_name {mustBeAscii(base_name,240)} = ''
        header (1,1) nfx.FileHeader
        layers {mustBeMIEObjects(layers,'nfx.MIMCSA')} = nfx.MIMCSA.empty(1,0)
        camera_sets {mustBeMIEObjects(camera_sets,'nfx.CAMSDA')} = nfx.CAMSDA.empty(1,0)
        camera_ids {mustBeMIEObjects(camera_ids,'nfx.MICIDA')} = nfx.MICIDA.empty(1,0)
        intervals {mustBeMIEObjects(intervals,'nfx.TMINTA')} = nfx.TMINTA.empty(1,0)
        blocks {mustBeMIEObjects(blocks,'nfx.MotionBlock')} = nfx.MotionBlock.empty(1,0)
        quicklooks {mustBeMIEObjects(quicklooks,'nfx.ImageSegment')} = nfx.ImageSegment.empty(1,0)
        file_templates {mustBeMIETemplates} = struct('camera_set_index',{},'time_interval_index',{},'file',{})
        manifest_template {mustBeMIEObjects(manifest_template,'nfx.File')} = nfx.File.empty(1,0)
        manifest {mustBeLogicalScalar} = true
        manifest_mtimfa {mustBeLogicalScalar} = false
    end
    properties (Dependent, SetAccess = private)
        pixelsLoaded % True if all available images and quick looks are retained
    end
    properties (Access = private)
        importedLayouts = struct('filename', {}, 'file', {}, 'images', {})
        listMarkings = struct('clsy', {}, 'ctlh', {}, 'members', {})
    end
    methods
        function obj = MIECollection(options) %#codegen
            %MIECollection - Construct editable collection definitions
            arguments
                options.?nfx.MIECollection
            end
            obj.header = nfx.FileHeader();
            if isfield(options,'base_name'), obj.base_name = options.base_name; end
            if isfield(options,'header'), obj.header = options.header; end
            if isfield(options,'layers'), obj.layers = options.layers; end
            if isfield(options,'camera_sets'), obj.camera_sets = options.camera_sets; end
            if isfield(options,'camera_ids'), obj.camera_ids = options.camera_ids; end
            if isfield(options,'intervals'), obj.intervals = options.intervals; end
            if isfield(options,'blocks'), obj.blocks = options.blocks; end
            if isfield(options,'quicklooks'), obj.quicklooks = options.quicklooks; end
            if isfield(options,'file_templates'), obj.file_templates = options.file_templates; end
            if isfield(options,'manifest_template'), obj.manifest_template = options.manifest_template; end
            if isfield(options,'manifest'), obj.manifest = options.manifest; end
            if isfield(options,'manifest_mtimfa'), obj.manifest_mtimfa = options.manifest_mtimfa; end
        end
        function obj = plus(obj,block) %#codegen
            %PLUS - Append a supplied temporal block by value
            arguments
                obj (1,1) nfx.MIECollection
                block (1,1) nfx.MotionBlock
            end
            obj.blocks(end+1) = block;
        end
        function value = get.pixelsLoaded(obj)
            value = all([obj.quicklooks.pixelsLoaded]);
            for k = find([obj.blocks.available])
                value = value && obj.blocks(k).image.pixelsLoaded;
            end
        end

        function [obj, ok, status] = readBlock(obj, index, options)
            %READBLOCK - Return a collection with one available block loaded
            %   [C, OK, STATUS] = C.readBlock(K) retains that block's pixels
            %   on success. Limits apply to this block. Use the image method
            %   readRegion(Frame=N) for a temporary frame or chip instead.
            arguments
                obj (1,1) nfx.MIECollection
                index
                options.MaxPixels
                options.MaxBytes
                options.MemoryWarningBytes
                options.Backend
                options.Threads
                options.JPEG2000Backend
                options.JPEG2000Threads
            end
            status = nfx.internal.readStatus(); ok = false;
            status.scope = 'collection'; status.pixels_complete = obj.pixelsLoaded;
            if nfx.internal.validReadLimit(index) && index <= numel(obj.blocks)
                status.index = index;
            end
            if status.index == 0 || ~obj.blocks(index).available
                status.code = 'InvalidInput';
                status.message = 'Select an available block by its one-based index.';
                status.metadata_complete = nfx.internal.metadataComplete(obj.validate());
                return
            end
            args = namedargs2cell(options);
            [image, ok, child] = obj.blocks(index).image.read(args{:});
            if ~ok
                if isempty(child.path)
                    child.scope = status.scope; child.index = index;
                end
                child.pixels_complete = status.pixels_complete;
                child.metadata_complete = nfx.internal.metadataComplete(obj.validate());
                status = child; return
            end
            candidate = obj; candidate.blocks(index).image = image;
            report = candidate.validate();
            status.metadata_complete = nfx.internal.metadataComplete(report);
            if ~report.valid
                ok = false; status.code = 'MalformedFile';
                status.message = report.issues(1).message; return
            end
            obj = candidate;
            status.pixels_complete = obj.pixelsLoaded;
        end

        function report = validate(obj) %#codegen
            %VALIDATE - Check the entire planned collection before output
            arguments
                obj (1,1) nfx.MIECollection
            end
            [~,report] = completePlan(obj);
        end
        function files = plan(obj) %#codegen
            %PLAN - Return validated filename and File values without writing
            %   FILES is a struct row with filename, file, camera_set_index,
            %   time_interval_index and manifest fields, in filename-list
            %   order. Changes to a returned File leave OBJ unchanged.
            arguments
                obj (1,1) nfx.MIECollection
            end
            [files,report] = completePlan(obj); requireValid(report);
        end
        function published = write(obj,folder,options) %#codegen
            %WRITE - Validate all outputs, then publish files and the manifest
            %   PATHS = WRITE(OBJ,FOLDER) returns published paths in write
            %   order. Overwrite=true permits per-file replacement.
            %   PassThrough=true copies structurally checked, unchanged
            %   deferred payloads without sample checks. MaxBytes limits the
            %   deferred bytes per member. MaxPixels limits one decode.
            %   A collection with deferred inputs stages every member in the
            %   output folder before publishing any of them.
            %   A later failure reports the paths already published; output
            %   protection applies per file, not to the collection as a unit.
            arguments
                obj (1,1) nfx.MIECollection
                folder {mustBeTextScalar,mustBeNonempty}
                options.Overwrite {mustBeLogicalScalar} = false
                options.PassThrough {mustBeLogicalScalar} = false
                options.MaxPixels
                options.MaxBytes
                options.MemoryWarningBytes
            end
            files = plan(obj); folder = char(folder);
            if ~isfolder(folder), error('nfx:Destination','The collection folder must already exist.'); end
            paths = cell(1,numel(files));
            for k = 1:numel(files)
                paths{k} = fullfile(folder,files(k).filename);
                if isfolder(paths{k}), error('nfx:Destination','A collection destination is a directory: %s',paths{k}); end
                if isfile(paths{k}) && ~options.Overwrite
                    error('nfx:Exists','A collection destination exists: %s',paths{k});
                end
            end
            order = [find(~[files.manifest]) find([files.manifest])];
            published = publishCollection(files, paths, order, options, ...
                ~obj.pixelsLoaded, @(file) file.checkSources());
        end
    end
    methods (Static)
        function [collection, ok, status] = read(source, options)
            %read - Restore a complete explicitly named MIE collection
            %   [OBJ, OK, STATUS] = nfx.MIECollection.read(MANIFEST) reads
            %   the FILEnnn lists relative to their manifest directory.
            %   Supply a cell or string vector of filenames for an explicit
            %   collection, including one without a manifest. List order
            %   does not matter. Directories are never scanned for members.
            %   readAll defaults to true for collections. readAll=false
            %   binds every member's metadata while deferring all imagery,
            %   including quick looks. Use readBlock to retain one block.
            %
            %   MaxBytes and MaxPixels bound aggregate bytes and decoded
            %   samples; both default to FLINTMAX, as does MaxFiles.
            %   MemoryWarningBytes defaults to 4*2^30 bytes (4 GiB). Larger
            %   estimated buffers warn and continue. Inf disables warnings.
            %   Failure returns a default scalar and diagnostic.
            %   Backend and Threads apply to every frame. JPEG2000Backend
            %   and JPEG2000Threads override these choices for C8 frames.
            %
            %   See also File.read, readBlock, plan, write
            arguments
                source
                options.readAll = true
                options.MaxBytes = flintmax
                options.MaxPixels = flintmax
                options.MaxFiles = flintmax
                options.MemoryWarningBytes = 4 * 2^30
                options.Backend
                options.Threads
                options.JPEG2000Backend
                options.JPEG2000Threads
            end
            [collection, ok, status] = nfx.internal.CollectionReader.read(source, options);
        end
    end
    methods (Static, Access = ?nfx.internal.CollectionReader)
        function obj = captureReadLayouts(obj, files)
            %captureReadLayouts - Retain imported metadata area boundaries
            for k = 1:numel(files)
                if ~files(k).manifest, continue; end
                % The checked FILE lists enumerate all members in order.
                first = 1;
                for j = 1:numel(files(k).file.texts)
                    segment = files(k).file.texts(j);
                    h = segment.header;
                    if startsWith(h.textid, 'FILE')
                        last = first + nnz(segment.data == newline) - 1;
                        group = files(first:last);
                        obj.listMarkings(end+1) = struct( ...
                            'clsy', h.tsclsy, 'ctlh', h.tsctlh, ...
                            'members', [[group.camera_set_index]; [group.time_interval_index]]);
                        first = last + 1;
                    end
                end
            end
        end
        function [definitions, report] = readDefinitions(obj)
            %readDefinitions - Validate imported collection definitions
            [definitions, report] = mieCollectionDefinitions(obj);
        end
        function [files, report] = bindReadFiles(files)
            %bindReadFiles - Validate imports against their complete context
            inputs = collectionContextInputs(files);
            report = newReport('MIE imported collection');
            for k = 1:numel(files)
                files(k).file = bindContext(files(k).file, inputs(k));
                report = mergeReport(report, validate(files(k).file), ...
                    sprintf('files(%.0f).', k));
            end
        end
    end
    methods (Access = private)
        function [files,report] = completePlan(obj) %#codegen
            %completePlan - Bind all collection contexts before file preflight
            [files,report] = mieCollectionPlan(obj, obj.listMarkings);
            report.scope = 'MIE complete collection';
            if ~report.valid, return; end
            for k = 1:numel(files)
                files(k).file = restoreTRELayout(files(k).file);
                % Legacy MAT collections keyed the layout by filename.
                for j = 1:numel(obj.importedLayouts)
                    hint = obj.importedLayouts(j);
                    if strcmp(files(k).filename, hint.filename)
                        files(k).file = restoreTRELayout(files(k).file, hint);
                        break
                    end
                end
            end
            inputs = collectionContextInputs(files);
            for k = 1:numel(files)
                if inputs(k).required, files(k).file = bindContext(files(k).file,inputs(k)); end
                report = mergeReport(report,validate(files(k).file),sprintf('files(%.0f).',k));
            end
        end
    end
end

function mustBeMIETemplates(value) %#codegen
    %mustBeMIETemplates - Require indexed file templates without conversion
    if ~isstruct(value) || ~(isrow(value) || isempty(value)) || ...
            ~all(isfield(value,{'camera_set_index','time_interval_index','file'})) || numel(fieldnames(value)) ~= 3
        error('nfx:MIETemplates','Supply camera_set_index/time_interval_index/file row structs.');
    end
    for k = 1:numel(value)
        mustBeMetadata(value(k).camera_set_index,1,999,1);
        mustBeMetadata(value(k).time_interval_index,1,999999,1);
        if ~isa(value(k).file,'nfx.File') || ~isscalar(value(k).file)
            error('nfx:MIETemplates','Each template must contain one NFX File.');
        end
    end
end
