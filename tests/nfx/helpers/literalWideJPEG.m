function [bytes, pixels, stream] = literalWideJPEG()
    %literalWideJPEG - Constant full-width SOF3 frame beyond libjpeg's 65500
    [~, ~, stream] = literalJPEG(8, Size=[1 1], Block=[0 0], Pixels=uint8(128));
    sof = find(stream(1:end-1) == 255 & stream(2:end) == 195, 1);
    stream(sof + (7:8)) = 255;
    % Each residual for this constant image is five zero bits.
    stream = [stream(1:end-3) zeros(1, 40959, 'uint8') uint8(31) stream(end-1:end)];
    bytes = literalJPEG(8, Size=[1 65535], Block=[0 0], Payload=stream);
    bytes(10:11) = uint8('06');
    pixels = repmat(uint8(128), 1, 65535);
end
