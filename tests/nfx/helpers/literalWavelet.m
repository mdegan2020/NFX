function [file, pixels, stream, offset] = literalWavelet(bits, profile)
    %literalWavelet - Independent C8 file with only empty JPEG 2000 packets
    % With zero wavelet coefficients the inverse DC shift produces one
    % constant unsigned sample. No encoder or NFX functions are needed.
    if nargin < 1, bits = 11; end
    if nargin < 2, profile = 'NPJE'; end
    epje = strcmp(profile, 'EPJE');
    parts = 1 + 5 * epje;
    packets = 120 / parts;
    partLength = 12 + 5 + packets + 2 + packets;
    % SOC, SIZ, COD and reversible QCD with two guard bits. The signalled
    % subband exponents differ from OpenJPEG's default choices.
    gains = [1 2 2 3 2 2 3 2 2 3 2 2 2 1 1 2];
    stream = uint8([255 79 255 81 0 41 0 2 0 0 0 32 0 0 0 32 ...
        zeros(1, 8) 0 0 4 0 0 0 4 0 zeros(1, 8) 0 1 bits-1 1 1 ...
        255 82 0 12 0 epje 0 20 0 5 4 4 0 1 ...
        255 92 0 19 64 8 * (bits + gains)]);
    sizeBytes = [0 0 floor(partLength / 256) mod(partLength, 256)];
    entries = repmat([zeros(1, 2 * epje) sizeBytes], 1, parts);
    stream = [stream uint8([255 85 0 4+numel(entries) 0 64+32*epje entries])];
    for k = 1:parts
        part = [255 144 0 10 0 0 sizeBytes k-1 parts ...
            255 88 0 3+packets 0 ones(1, packets) 255 147 zeros(1, packets)];
        stream = [stream uint8(part)]; %#ok<AGROW>
    end
    stream = [stream uint8([255 217])];
    pixels = repmat(uint16(2 ^ (bits - 1)), 32);
    if bits == 8, pixels = uint8(pixels); end

    % The producer truncates COMRAT, supplies independent layer targets,
    % and places J2KLRA between two other TREs.
    rate = 8 * numel(stream) / numel(pixels);
    ladder = [0.03125 0.0625 0.125 0.25 0.5 0.6 0.7 0.8 0.9 1 ...
        1.1 1.2 1.3 1.5 1.7 2 2.3 3.5 3.9 rate];
    layers = [sprintf('%d0500001020', 2 * epje) ...
        sprintf('%03d%09.6f', [0:19; ladder])];
    records = [uint8('FREESA00001') uint8(255) uint8('J2KLRA00251') ...
        uint8(layers) uint8('FREESA00002') uint8([255 255])];
    raw = literalReaderFile();
    % Include populated classification system and handling fields.
    raw(121:122) = uint8('US');
    raw(134) = uint8('1');
    raw(529:530) = uint8('US');
    raw(542) = uint8('1');
    header = [raw(405:737) uint8('0000003200000032INTMONO    VIS     ') ...
        uint8(sprintf('%02dR 0C8N%03d', bits, floor(10 * rate))) ...
        uint8('1M 478.5 N   00B0001000110241024') uint8(sprintf('%02d', bits)) ...
        raw(814:838) uint8(sprintf('%05d000', numel(records) + 3)) records];
    offset = 404 + numel(header);
    file = [raw(1:404) header stream];
    file(343:354) = uint8(sprintf('%012d', numel(file)));
    file(364:379) = uint8(sprintf('%06d%010d', numel(header), numel(stream)));
end
