function bytes = waveletMemory(dimensions, native, threads)
    %waveletMemory - Additional component buffers for a C8 read or batch
    if nargin < 3, threads = 1; end
    if native
        % Budget an int32 tile and its output components per decoder.
        % Long single-band runs can keep one tile per worker in flight.
        % Hardware concurrency can reduce the actual worker count.
        tiles = prod(ceil(dimensions(:, 1:2) / 1024), 2);
        sizes = 8 * prod(min(1024, dimensions(:, 1:2)), 2) .* dimensions(:, 3);
        bytes = sum(sizes);
        if all(dimensions(:, 3) == 1 & tiles <= 1024)
            workers = min(threads, floor(sum(tiles) / 2));
            bytes = max(bytes, max(sizes) * workers);
        end
    else
        bytes = 4 * max(prod(dimensions, 2));
    end
end
