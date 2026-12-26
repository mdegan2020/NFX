function yes = isAllocationFailure(exception)
    %isAllocationFailure - Recognize MATLAB host array size and memory failures
    yes = contains(exception.identifier, 'nomem', IgnoreCase=true) || ...
        contains(exception.identifier, 'sizeLimit', IgnoreCase=true);
end
