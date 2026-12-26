function [rows, cols] = jpegBlockBounds(info, k)
    %jpegBlockBounds - Significant region of a row-major JPEG block
    y = floor((k - 1) / info.across) * info.height;
    x = mod(k - 1, info.across) * info.width;
    rows = y + 1:min(y + info.height, info.rows);
    cols = x + 1:min(x + info.width, info.columns);
end
