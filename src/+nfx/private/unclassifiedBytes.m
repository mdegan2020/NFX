function bytes = unclassifiedBytes(system, handling) %#codegen
    %unclassifiedBytes - JBP 5.10.1 security group for explicit U headers
    bytes = [uint8('U') textField(system, 2) textField('', 11) ...
        textField(handling, 2) textField('', 151)];
end
