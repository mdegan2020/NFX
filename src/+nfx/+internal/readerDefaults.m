function value = readerDefaults() %#codegen
    %readerDefaults - Scalar host decoder settings carried by value objects
    value = struct('backend', 'auto', 'threads', 4, ...
        'jpeg2000Backend', 'auto', 'jpeg2000Threads', 4);
end
