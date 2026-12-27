function value = emptyOverflowLayout() %#codegen
    %emptyOverflowLayout - Retain DES positions independently of owner metadata
    value = struct('index', {}, 'owner', {}, 'item', {});
end
