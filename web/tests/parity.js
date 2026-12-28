// Additional shared MATLAB/Web probes. The original nine handoff fixtures
// and the two historical MATLAB captures stay independent of these inputs.
import { cases, full } from "./fixtures.js";

const patch = (source, at, value) => source.slice(0, at) + value + source.slice(at + value.length);
const valid = (name, ...payloads) => ({ name, payloads });
const invalid = (name, payload, error) => ({ name, payloads: [payload], error });
const unadjusted = patch(full, 184, "00");
const remapped = cases.find(c => c.name === "remapped").payloads[0];
const [first, next] = cases.find(c => c.name === "split").payloads;
const reference = "12d03.0002 12d002.1   1.0000E-01";
const parameter = word => patch(full, 1068, "15d01.1    ").replace("0050002ONE  TWO  ",
    String(word.length).padStart(3, "0") + "0001" + word);
const scanner = method => patch(full.slice(0, 842) + "N" + full.slice(870), 405, method.padEnd(15));

export const parity = [
    valid("zeroDateAndTime", unadjusted),
    valid("zeroDateOnly", patch(unadjusted, 194, "----------")),
    valid("zeroTimeOnly", patch(unadjusted, 186, "--------")),
    valid("zeroLeapDay", patch(unadjusted, 186, "20240229235959.999")),
    invalid("zeroBadDay", patch(unadjusted, 186, "20260229"), "InvalidPayload"),
    invalid("zeroBadClock", patch(unadjusted, 194, "240000.000"), "InvalidPayload"),
    invalid("adjustedNoDay", patch(full, 186, "--------"), "InvalidPayload"),
    invalid("adjustedNoTime", patch(full, 194, "----------"), "InvalidPayload"),
    ...["11c", "12d", "13e", "15d"].map(tag => valid("sigma" + tag,
        patch(full, 1068, tag + "01.1    " + tag + "1.001   0.00000E00").replace("ONE  ", "12345"))),
    valid("untargetedText", full.replace("ONE  ", "1,2,3")),
    valid("parameterZero", parameter("0e-999")),
    valid("parameterSigned", parameter(" -1.23e+2 ")),
    valid("parameterSubnormal", parameter("1e-323")),
    invalid("parameterComma", parameter("1,2,3"), "InvalidReference"),
    invalid("parameterHex", parameter("0x123"), "InvalidReference"),
    invalid("parameterComplex", parameter("1+0i"), "InvalidReference"),
    invalid("parameterUnderflow", parameter("1e-999"), "InvalidReference"),
    invalid("parameterOverflow", parameter("1e999"), "InvalidReference"),
    valid("negativeZeroSigma", patch(full, 1068, "11c01.1    11c1.001   -0.0000E00")),
    valid("negativeZeroCorrelation", patch(full, 1068, "12d01.1    12d1.002   -0.0000E00")),
    valid("zeroCorrelation", patch(full, 1068, "12d01.1    12d1.002   0.00000E00")),
    valid("remappedIndex", remapped.replace("12d3.2     12d2.1     1.0000E-01", reference)),
    valid("continuedIndex", first.slice(0, -6) + "00112d01.0002 12d001.1   1.0000E-01" + "000", next),
    { ...valid("laterTarget", first.slice(0, -6) + "001" + reference + "000", next),
        error: "InvalidReference" },
    invalid("zeroGroup", patch(full, 1068, "11c00.01   "), "InvalidReference"),
    invalid("zeroSample", patch(full, 1068, "11c01.0    "), "InvalidReference"),
    invalid("missingGroup", patch(full, 1068, "11c02.1    "), "InvalidReference"),
    invalid("missingSample", patch(full, 1068, "12d01.3    "), "InvalidReference"),
    invalid("badSeparator", patch(full, 1068, "13e01..1   "), "InvalidReference"),
    valid("pushbroomEight", patch(scanner("Pushbroom"), 125, "8")),
    valid("whiskbroomEight", patch(scanner("Whiskbroom"), 125, "8")),
    invalid("pushbroomNine", scanner("Pushbroom"), "InvalidPayload"),
    valid("fills", patch(patch(patch(full, 241, "--------"), 303, "------------"), 396, "--------")),
];
