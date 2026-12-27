classdef (Hidden) TREStore
    %TREStore - Ordered value snapshots shared by NITF metadata owners
    properties (SetAccess = private)
        records
    end
    properties (Access = private)
        nextId = 1
        codes = struct('clsy', '', 'ctlh', '')
        markedIds = zeros(1, 0)
        derivedTags = repmat(' ', 0, 6)
        markedFrom = 0
        layerPosition = 0
        packing = [-1 -1 0]
        % An imported MIE owner can temporarily shed catalog or timing
        % records. Keep its area partition with that owner across copies.
        original = struct('records', {}, 'packing', {})
    end
    properties (Dependent, SetAccess = private)
        ids
        tags
        overflowMarkings
    end
    methods (Static)
        function obj = fromSnapshots(records, packing, markings) %#codegen
            %fromSnapshots - Restore already checked homogeneous snapshots
            %   Internal deserialization supplies contiguous local IDs.
            obj = nfx.internal.TREStore();
            obj.records = records;
            if nargin > 1, obj.packing = packing; end
            if nargin > 2 && (~isempty(markings.clsy) || ~isempty(markings.ctlh))
                obj.codes = markings;
                obj.markedIds = [records(sum(packing(1:2))+1:end).id];
            end
            if ~isempty(records)
                obj.nextId = max([records.id]) + 1;
            end
        end
    end
    methods
        function obj = TREStore() %#codegen
            %TREStore - Initialize variable-length homogeneous snapshots
            obj.records = nfx.internal.emptyTRERecords();
        end
        function obj = retain(obj, keep, source) %#codegen
            %retain - Save the full layout when separating MIE metadata.
            % Source includes the derived J2KLRA, unlike the editable list.
            if nargin > 2 && obj.packing(1) >= 0
                obj.original = struct('records', source.records, 'packing', obj.packing);
            end
            if ~isempty(obj.markedIds)
                removed = obj.records(~keep);
                marked = ismember([removed.id], obj.markedIds);
                if nargin > 2 && any(marked)
                    % The collection planner will issue fresh attachment
                    % IDs when it puts back timing and catalog records.
                    obj.derivedTags = vertcat(removed.tag);
                    obj.markedFrom = find(marked, 1);
                end
                obj.markedIds = obj.markedIds(~ismember(obj.markedIds, [removed.id]));
            end
            if obj.layerPosition > 0
                obj.layerPosition = nnz(keep(1:obj.layerPosition-1)) + 1;
            end
            obj.records = obj.records(keep);
            obj.packing = [-1 -1 0];
        end
        function obj = restoreLayout(obj, hint) %#codegen
            %restoreLayout - Reuse a partition for unchanged metadata
            % An M10 destination hint cannot override a copied owner's
            % partition, even if it has the very same record bytes.
            if obj.packing(1) >= 0, return; end
            if ~isempty(obj.original)
                hint = obj.original;
            elseif nargin < 2 || ~isempty(obj.markedIds)
                return
            end
            if numel(obj.records) ~= numel(hint.records), return; end
            for k = 1:numel(obj.records)
                if ~strcmp(obj.records(k).tag, hint.records(k).tag) || ...
                        ~isequal(obj.records(k).payload, hint.records(k).payload)
                    return
                end
            end
            obj.packing = hint.packing;
            if obj.markedFrom > 0
                obj.markedIds = [obj.records(sum(obj.packing(1:2))+1:end).id];
                obj.derivedTags = repmat(' ', 0, 6);
                obj.markedFrom = 0;
            end
            obj.original = obj.original([]);
        end
        function obj = repack(obj) %#codegen
            %repack - Recompute area placement after an attachment change
            obj.packing = [-1 -1 0];
            obj.layerPosition = 0;
            obj.markedIds(obj.markedIds == 0) = [];
        end
        function codes = get.overflowMarkings(obj) %#codegen
            codes = struct('clsy', '', 'ctlh', '');
            if ~isempty(obj.markedIds), codes = obj.codes; end
        end
        function count = inlineLimit(obj) %#codegen
            %inlineLimit - A surviving marked record must stay in overflow
            count = numel(obj.records);
            if isempty(obj.markedIds), return; end
            first = find(ismember([obj.records.id], obj.markedIds), 1);
            if ~isempty(first), count = first - 1; end
        end
        function obj = withJPEG2000(obj,payload)
            %withJPEG2000 - Insert the derived record at its original position
            record = struct('tag','J2KLRA','payload',payload,'id',0);
            k = obj.layerPosition;
            if k == 0, k = numel(obj.records) + 1; end
            obj.records = [obj.records(1:k-1) record obj.records(k:end)];
        end
        function obj = withoutJPEG2000(obj) %#codegen
            %withoutJPEG2000 - Remove the derived record but retain packing
            k = find(strcmp({obj.records.tag}, 'J2KLRA'), 1);
            if ~isempty(k)
                % A trailing layer record follows later attachments, e.g.
                % when a MotionBlock temporarily separates its MTIMSA.
                obj.layerPosition = 0;
                if k < numel(obj.records), obj.layerPosition = k; end
                obj.records(k) = [];
            end
        end
        function value = get.ids(obj) %#codegen
            %get.ids - Return logical identities in insertion order
            value = unique([obj.records.id], 'stable');
        end
        function value = get.tags(obj) %#codegen
            %get.tags - Return one tag per logical attachment
            ids = obj.ids;
            value = repmat(' ', numel(ids), 6);
            for k = 1:numel(ids)
                value(k,:) = obj.records(find([obj.records.id] == ids(k), 1)).tag;
            end
        end
        function obj = attach(obj, tre, owner) %#codegen
            %ATTACH - Validate placement and capture the supplied record
            switch class(tre)
                % BEGIN published TRE attachment
                case 'nfx.ACCHZB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.ACCPOB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.ACCVTB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.ASTORA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.ATTPTA'
                    legal = any(strcmp(owner, {'file', 'image'}));
                case 'nfx.BCHIPA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.BNDPLB'
                    legal = any(strcmp(owner, {'file', 'image'}));
                case 'nfx.CCINFA'
                    legal = any(strcmp(owner, {'file', 'image', 'text'}));
                case 'nfx.COMNTA'
                    legal = any(strcmp(owner, {'file', 'image', 'text'}));
                case 'nfx.CSEPHA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.CSEXRA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.CSPROA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.CSSFAA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.EXOPTA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.EXPLTB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.FACCBB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.GEOLOB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.GRDPSB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.IOMAPA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.ISACPA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.ISASIA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.ISATPA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.J2KLRB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.MAPLOB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.MENSRB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.MITOCA'
                    legal = any(strcmp(owner, {'file'}));
                case 'nfx.MTIRPB'
                    legal = any(strcmp(owner, {'file', 'image'}));
                case 'nfx.NBLOCA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.PATCHB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.PIAEQA'
                    legal = any(strcmp(owner, {'image', 'text'}));
                case 'nfx.PIAEVA'
                    legal = any(strcmp(owner, {'image', 'text'}));
                case 'nfx.PIAIMC'
                    legal = any(strcmp(owner, {'file', 'image'}));
                case 'nfx.PIAPEB'
                    legal = any(strcmp(owner, {'image', 'text'}));
                case 'nfx.PIAPRD'
                    legal = any(strcmp(owner, {'file'}));
                case 'nfx.PIATGB'
                    legal = any(strcmp(owner, {'image', 'text'}));
                case 'nfx.PIXMTA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.PRJPSB'
                    legal = any(strcmp(owner, {'file', 'image'}));
                case 'nfx.REGPTB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.REGPTC'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.RELCCA'
                    legal = any(strcmp(owner, {'file', 'image', 'text'}));
                case 'nfx.RSMAPA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.RSMDCA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.RSMECA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.S2EVPA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.SECTGA'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.SNSPSB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.SOURCB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.STDIDC'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.STREOB'
                    legal = any(strcmp(owner, {'image'}));
                case 'nfx.SYSIDA'
                    legal = any(strcmp(owner, {'file', 'image', 'text'}));
                case 'nfx.USE00A'
                    legal = any(strcmp(owner, {'image'}));
                % END published TRE attachment
                case {'nfx.PIXQLA','nfx.CSCCGA','nfx.MSTGTA','nfx.BLOCKA'}
                    legal = strcmp(owner, 'image');
                case {'nfx.GEOPSB','nfx.BNDPLC'}
                    legal = any(strcmp(owner, {'file','image'}));
                case {'nfx.XMLDCA','nfx.SECURA','nfx.ENGRDA'}
                    legal = any(strcmp(owner, {'file','image','text'}));
                case {'nfx.RPC00B','nfx.CSCRNA','nfx.ICHIPB','nfx.MTIMSA','nfx.AIMIDB','nfx.ACFTB','nfx.HISTOA','nfx.BANDSB','nfx.SENSRB', ...
                        'nfx.RSMIDA','nfx.RSMPCA','nfx.RSMPIA','nfx.RSMGGA','nfx.RSMGIA','nfx.RSMAPB','nfx.RSMECB','nfx.RSMDCB', ...
                        'nfx.CSRLSB','nfx.CSWRPB'}
                    legal = strcmp(owner, 'image');
                case 'nfx.FCRNSA'
                    legal = strcmp(owner, 'image') || ...
                        (any(strcmp(owner, {'file','text'})) && any(strcmp(tre.predict_corners, {'Y','N'})));
                case {'nfx.MIMCSA','nfx.CSDIDA','nfx.TMINTA','nfx.CAMSDA','nfx.MTIMFA','nfx.MICIDA'}
                    legal = strcmp(owner, 'file');
                case {'nfx.MATESA','nfx.ILLUMB','nfx.CSEXRB'}
                    legal = any(strcmp(owner, {'file','image'}));
                case 'nfx.FREESA'
                    legal = any(strcmp(owner, {'file','image','text'}));
                case {'nfx.FSYNWA','nfx.FASYWA','nfx.CONTXA'}
                    % Validate fields before inspecting the serialized context.
                    bytes(tre);
                    legal = any(strcmp(owner,{'file','image'})) && tre.allowsPlacement(owner);
                otherwise
                    error('nfx:UnsupportedTRE', 'This concrete TRE is not supported.');
            end
            if ~legal && ~strcmp(owner,'wrapped')
                error('nfx:TREPlacement', '%s cannot attach to %s.', tre.cetag, owner);
            end
            snapshots = physicalRecords(tre);
            if obj.nextId >= flintmax
                error('nfx:AttachmentId', 'Attachment identity space is exhausted.');
            end
            for k = 1:numel(snapshots)
                obj.records(end+1) = struct('tag', snapshots(k).tag, 'payload', snapshots(k).payload, 'id', obj.nextId);
            end
            if obj.markedFrom > 0
                % A catalog can have repeated tags on opposite sides of
                % the overflow boundary. Match one occurrence at a time.
                tag = snapshots(1).tag;
                matches = find(all(obj.derivedTags == tag, 2));
                if ~isempty(matches)
                    occurrence = nnz(strcmp({obj.records.tag}, tag));
                    if occurrence <= numel(matches) && matches(occurrence) >= obj.markedFrom
                        obj.markedIds(end+1) = obj.nextId;
                    end
                end
            end
            obj.nextId = obj.nextId+1;
            obj.packing = [-1 -1 0];
        end
        function obj = remove(obj, id) %#codegen
            %REMOVE - Remove every physical record in a logical attachment
            selected = [obj.records.id] == id;
            if ~any(selected), error('nfx:UnknownAttachment', 'No TRE attachment has ID %g.', id); end
            obj = obj.retain(~selected);
        end
        function [inline, overflow] = areas(obj, capacity) %#codegen
            %AREAS - Keep a whole-record prefix inline and move its suffix
            lengths = zeros(1, numel(obj.records));
            for k = 1:numel(lengths), lengths(k) = 11+numel(obj.records(k).payload); end
            count = find(cumsum(lengths) > capacity, 1)-1;
            if isempty(count), count = numel(lengths); end
            if obj.packing(1) >= 0
                count = obj.packing(1);
            else
                count = min(count, obj.inlineLimit());
            end
            inline = encode(obj.records(1:count), sum(lengths(1:count)));
            overflow = encode(obj.records(count+1:end), sum(lengths(count+1:end)));
        end
        function [extended, user, overflow, overflowUser] = modelAreas(obj, capacity) %#codegen
            %modelAreas - Fill extended then user areas for GLAS/GFM metadata
            %   Each area retains a whole-record prefix. An indivisible record
            %   that exceeds the area capacity remains in the overflow suffix.
            if obj.packing(1) >= 0
                first = obj.packing(1); last = first + obj.packing(2);
                lengths = zeros(1, numel(obj.records));
                for k = 1:numel(lengths), lengths(k) = 11 + numel(obj.records(k).payload); end
                extended = encode(obj.records(1:first), sum(lengths(1:first)));
                user = encode(obj.records(first+1:last), sum(lengths(first+1:last)));
                overflow = encode(obj.records(last+1:end), sum(lengths(last+1:end)));
                overflowUser = logical(obj.packing(3));
                return
            end
            overflowUser = containsGLAS(obj.records);
            user = zeros(1,0,'uint8');
            if ~overflowUser
                [extended,overflow] = areas(obj,capacity); return
            end
            lengths = zeros(1,numel(obj.records));
            for k = 1:numel(lengths), lengths(k) = 11+numel(obj.records(k).payload); end
            first = find(cumsum(lengths) > capacity,1)-1;
            if isempty(first), first = numel(lengths); end
            second = find(cumsum(lengths(first+1:end)) > capacity,1)-1;
            if isempty(second), second = numel(lengths)-first; end
            last = min(first + second, obj.inlineLimit());
            first = min(first, last);
            extended = encode(obj.records(1:first),sum(lengths(1:first)));
            user = encode(obj.records(first+1:last),sum(lengths(first+1:last)));
            overflow = encode(obj.records(last+1:end),sum(lengths(last+1:end)));
        end
    end
end

function value = containsGLAS(records) %#codegen
    %containsGLAS - Recognize model leaves inside validated metadata wrappers
    value = false;
    for k = 1:numel(records)
        data = records(k).payload; tag = records(k).tag; first = 1; last = numel(data);
        while true
            if any(strcmp(tag,{'CSEXRB','CSRLSB','CSWRPB'})), value = true; return; end
            if strcmp(tag,'FSYNWA'), at = first+18;
            elseif strcmp(tag,'FASYWA'), at = first+48;
            elseif strcmp(tag,'CONTXA'), at = first+7+str2double(char(data(first+3:first+6)));
            else, at = last+1;
            end
            if at > numel(data), break; end
            tag = char(data(at:at+5)); length = str2double(char(data(at+6:at+10)));
            first = at+11; last = first+length-1;
        end
    end
end

function value = encode(records, count) %#codegen
    %encode - Serialize validated snapshots without changing their order
    value = zeros(1, count, 'uint8');
    offset = 0;
    for k = 1:numel(records)
        record = records(k);
        framed = [uint8(record.tag) uint8(sprintf('%05.0f', numel(record.payload))) record.payload];
        value(offset+1:offset+numel(framed)) = framed;
        offset = offset+numel(framed);
    end
end
