function mustBeGLASIntegers(value) %#codegen
    %mustBeGLASIntegers - Preserve exact native uint64 values without coercion
    if ~isa(value,'uint64') || ~isreal(value) || ...
            ~(isrow(value) || isequal(size(value),[0 0]))
        error('nfx:GLASIntegers','Expected a real uint64 row vector.');
    end
end
