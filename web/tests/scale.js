// Deterministic scanner-style sample rows without any camera assumptions.
// The first physical record lives inline. The remaining runs, and an
// independent second attachment, live in an overflow DES.
import { container, descriptor, digits, image, minimal, prefix, reference, tre } from "./fixtures.js";

export const kinds = ["06a", "06b", "06c", "07b", "07c", "07d"];
const widths = [11, 12, 11, 10, 9, 10];
const chunk = 2500;
const sampleValue = (type, j) => type === 2 ? 1000 + j : (j + type) % 70;
const post = j => 1 + Math.floor(j / 2);

export function scanner(passes = 2) {
    const records = [];
    for (let pass = 0; pass < passes; ++pass) {
        for (const [i, key] of kinds.entries()) {
            const group = [records.length ? "NNNN" + reference + "NNNN00" : prefix + "00",
                "01", key, digits(chunk, 4)];
            for (let j = pass * chunk; j < (pass + 1) * chunk; ++j) {
                group.push(digits(post(j), 12));
                const value = sampleValue(i, j);
                group.push(i < 2 ? "+" + digits(value, widths[i] - 1) : digits(value, widths[i]));
            }
            group.push("00000000");
            records.push(group.join(""));
        }
    }
    const overflow = records.slice(1).map(s => tre(s)).join("") + tre(minimal);
    const file = container([[image(tre(records[0]), 1, "", { extended: 1 }), "Z"]], {
        des: [[descriptor("IXSHD"), overflow]],
    });
    return { file, records, count: passes * chunk };
}

export function verifyScale(value, count) {
    const series = value.sensor.time_stamped_data;
    if (series.length !== 6) throw new Error("Expected six time series");
    for (const [index, group] of series.entries()) {
        if (group.time_stamp_type !== kinds[index] ||
            group.time_stamp_time.length !== count || group.time_stamp_value.numeric.length !== count)
            throw new Error("Missing data for " + kinds[index]);
        for (let i = 0; i < count; ++i) {
            if (group.time_stamp_time[i] !== post(i) ||
                group.time_stamp_value.numeric[i] !== sampleValue(index, i))
                throw new Error("Incorrect post " + i + " in " + kinds[index]);
        }
    }
}
