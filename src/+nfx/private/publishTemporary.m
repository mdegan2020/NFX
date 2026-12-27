function publishTemporary(temporary, destination, overwrite) %#codegen
    %publishTemporary - Recheck the destination just before publication
    if isfolder(destination)
        error('nfx:Destination', 'The destination became a directory.');
    end
    if isfile(destination) && ~overwrite
        error('nfx:Exists', 'The destination appeared while writing.');
    end
    [ok, message] = movefile(temporary, destination);
    if ~ok
        error('nfx:PublishFailed', 'Could not replace the destination: %s', message);
    end
end
