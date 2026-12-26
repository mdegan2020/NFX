function bytes = readRange(fid, offset, count)
    %readRange - Read exactly one checked range at a zero-based offset
    if fseek(fid, offset, 'bof') ~= 0
        error('nfx:ReadSeek', 'Cannot seek to the deferred source range.');
    end
    [bytes, actual] = fread(fid, count, '*uint8');
    if actual ~= count
        error('nfx:ReadShort', 'The source ended within the selected range.');
    end
    bytes = reshape(bytes, 1, []);
end
