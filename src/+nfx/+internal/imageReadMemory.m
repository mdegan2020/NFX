function [retained, workspace, samples, encoded] = imageReadMemory(images, indices, decoders)
    %imageReadMemory - Estimate native arrays and payload buffers from headers
    if nargin < 3, decoders = nfx.internal.readerDefaults(); end
    retained = 0; workspace = 0; samples = 0; encoded = 0;
    for k = 1:numel(images)
        image = images(k);
        selected = any(indices == k);
        if ~image.pixelsLoaded && ~selected, continue; end
        h = image.header;
        count = h.nrows * h.ncols * image.number_bands * image.number_frames;
        samples = samples + count;
        sampleBytes = ceil(h.nbpp / 8);
        retained = retained + count * sampleBytes;
        if ~strcmp(h.ic, 'NC'), retained = retained + image.li; end
        lossless = nfx.internal.isLosslessJPEG(h.ic);
        if lossless
            % Five double vectors describe the retained JPEG block directory.
            retained = retained + 5 * 8 * h.nbpr * h.nbpc;
            if strcmp(h.ic, 'M5')
                % Budget both optional offset tables and two logical flags.
                retained = retained + (2 * 8 + 2) * h.nbpr * h.nbpc;
            end
        end
        if ~image.pixelsLoaded && selected
            encoded = encoded + image.li;
            % One segment is decoded at a time. Include its input buffer
            % and a native-size copy. C8 may also hold int32 codec components;
            % internal tile/packet workspace can add to this lower estimate.
            components = 0;
            if strcmp(h.ic, 'C8')
                components = 4 * count;
            elseif lossless
                rows = h.nppbv; cols = h.nppbh;
                if rows == 0, rows = h.nrows; end
                if cols == 0, cols = h.ncols; end
                % Budget the plan, its native copy and one padded frame
                % per worker. An edge frame can dwarf the output.
                decoder = decoders(min(k, numel(decoders)));
                plans = 1; workers = 1;
                if nfx.internal.useNativeJPEG(decoder, rows, cols)
                    plans = 2; workers = min(h.nbpr * h.nbpc, decoder.threads);
                end
                components = 4 * 8 * h.nbpr * h.nbpc * plans + ...
                    rows * cols * image.number_bands * sampleBytes * workers;
            end
            workspace = max(workspace, image.li + count * sampleBytes + components);
        end
    end
end
