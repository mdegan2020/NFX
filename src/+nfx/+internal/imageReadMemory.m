function [retained, workspace, samples, encoded, groups] = imageReadMemory(images, indices, decoders)
    %imageReadMemory - Estimate native arrays and payload buffers from headers
    if nargin < 3, decoders = nfx.internal.readerDefaults(); end
    retained = 0; workspace = 0; samples = 0; encoded = 0;
    groups = nfx.internal.readGroups(images, indices, decoders);
    wavelet = zeros(numel(images), 3);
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
            input = image.sourceBytes();
            encoded = encoded + input;
            % Input and native-size copy for one segment. Native C8 readers
            % write directly into the retained arrays. Count their additional
            % component storage across concurrent members below.
            components = 0;
            decoder = decoders(min(k, numel(decoders)));
            if strcmp(h.ic, 'C8')
                backend = nfx.internal.waveletBackend(decoder.jpeg2000Backend, false, h.nbpp);
                dimensions = [h.nrows h.ncols image.number_bands];
                if strcmp(backend, 'native')
                    wavelet(k, :) = dimensions;
                else
                    components = nfx.internal.waveletMemory(dimensions, false);
                end
            elseif lossless
                rows = h.nppbv; cols = h.nppbh;
                if rows == 0, rows = h.nrows; end
                if cols == 0, cols = h.ncols; end
                % Budget the plan, its native copy and one padded frame
                % per worker. An edge frame can dwarf the output.
                plans = 1; workers = 1;
                if nfx.internal.useNativeJPEG(decoder, rows, cols)
                    plans = 2; workers = min(h.nbpr * h.nbpc, decoder.threads);
                end
                components = 4 * 8 * h.nbpr * h.nbpc * plans + ...
                    rows * cols * image.number_bands * sampleBytes * workers;
            end
            if wavelet(k, 1) == 0
                workspace = max(workspace, input + count * sampleBytes + components);
            else
                workspace = max(workspace, input);
            end
        end
    end
    for k = 1:numel(groups)
        group = groups{k};
        if wavelet(group(1), 1) > 0
            threads = decoders(min(group(1), numel(decoders))).jpeg2000Threads;
            workspace = max(workspace, ...
                nfx.internal.waveletMemory(wavelet(group, :), true, threads));
        end
    end
end
