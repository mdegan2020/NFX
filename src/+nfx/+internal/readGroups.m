function groups = readGroups(images, indices, decoders)
    %readGroups - Batch adjacent selected C8 segments with a shared budget
    % Preserve request order and per-source overrides. Bound in-flight
    % payloads by the number of workers, even for very long collections.
    groups = cell(1, numel(indices));
    at = 1; n = 0;
    while at <= numel(indices)
        first = at;
        k = indices(at);
        decoder = decoders(min(k, numel(decoders)));
        threads = decoder.jpeg2000Threads;
        if threads > 1 && eligible(images(k), decoder)
            while at < min(numel(indices), first + threads - 1)
                next = indices(at + 1);
                choice = decoders(min(next, numel(decoders)));
                if choice.jpeg2000Threads ~= threads || ~eligible(images(next), choice)
                    break
                end
                at = at + 1;
            end
        end
        n = n + 1;
        groups{n} = indices(first:at);
        at = at + 1;
    end
    groups = groups(1:n);
end

function yes = eligible(image, decoder)
    yes = ~image.pixelsLoaded && strcmp(image.header.ic, 'C8') && ...
        strcmp(nfx.internal.waveletBackend(decoder.jpeg2000Backend, ...
            false, image.header.nbpp), 'native');
end
