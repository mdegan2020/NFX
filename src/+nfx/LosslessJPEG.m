classdef LosslessJPEG
    %LosslessJPEG - Immutable predictive JPEG snapshot from a NITF image
    %   IMAGE.compression returns this value after reading C5 or M5 pixels.
    %   CODESTREAM contains the complete original image payload. INFO
    %   describes the stored blocks in row-major block order, with
    %   zero-based offsets from the start of CODESTREAM. Omitted blocks
    %   have NaN offsets and length zero. INFO.mask retains the M5 offset
    %   tables, pad code and per-block flags. See ImageSegment.padMask.
    %   Metadata edits can reuse this snapshot. Assigning DATA drops it.
    %
    %   See also nfx.ImageSegment, nfx.File.read, nfx.JPEG2000

    properties (SetAccess = private)
        codestream = zeros(1, 0, 'uint8')
        profile = ''
        comrat = ''
        info = struct()
    end
    methods (Static, Access = {?nfx.internal.FileReader, ?nfx.ImageSegment})
        function [obj, pixels, ok, status] = restoreRead(data, entry, maxPixels, decoder)
            %restoreRead - Keep the original stream only after successful decoding
            obj = nfx.LosslessJPEG.empty(1, 0);
            [pixels, info, ok, status] = nfx.internal.readLosslessJPEG( ...
                data, entry, maxPixels, decoder);
            if ~ok, return; end
            obj = nfx.LosslessJPEG();
            obj.profile = entry.layout.ic;
            obj.comrat = entry.layout.comrat;
            obj.codestream = data;
            obj.info = info;
        end
    end
end
