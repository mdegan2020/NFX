#include "sensor_fields.hpp"
#include <charconv>
#include <cmath>
#include <initializer_list>

namespace nfx::metadata {
namespace {
using namespace detail;
using namespace sensor;
using std::size_t;

bool oneOf(View value, std::initializer_list<View> choices) {
    return std::find(choices.begin(), choices.end(), value) != choices.end();
}

bool date(View s) {
    if (s.size() != 8 || !digit(s.front())) return false;
    auto end = s.find('-');
    if (end == View::npos) end = 8;
    if (!digits(s.substr(0, end)) || (end != 8 && !fill(s.substr(end)))) return false;
    if (end <= 4) return true;
    const auto pair = [&](std::size_t at) {
        return (s[at] - '0') * 10 + s[at + 1] - '0';
    };
    if (end == 5) return s[4] <= '1';
    const int month = pair(4);
    if (month < 1 || month > 12) return false;
    if (end == 6) return true;
    const int y = 100 * pair(0) + pair(2);
    constexpr int days[] = {0,31,28,31,30,31,30,31,31,30,31,30,31};
    const auto leap = month == 2 && y % 4 == 0 && (y % 100 != 0 || y % 400 == 0);
    const auto last = days[month] + leap;
    if (end == 7) return 10 * (s[6] - '0') <= last;
    return pair(6) >= 1 && pair(6) <= last;
}

bool validText(const Field& f, View word) {
    if (word.empty() || fill(word)) return false;
    if (f.id == "02i" || f.id == "07e") return oneOf(word, {"Y", "N"});
    if (f.id == "03a") return oneOf(word, {"mm", "px"});
    if (f.id == "04a")
        return oneOf(word, {"Single Frame", "Multi-Frame", "Single MIDSI", "Multi-MIDSI",
                            "Pushbroom", "Whiskbroom"});
    if (f.id == "04b") return word.size() == 3 && digits(word);
    return f.format != 'D' || date(word);
}

std::string ordinal(size_t n) {
    char digits[24];
    const auto result = std::to_chars(digits, digits + sizeof(digits), n);
    return std::string(digits, result.ptr);
}

size_t indexValue(View digitsOnly) {
    if (!digits(digitsOnly)) return 0;
    size_t n = 0;
    for (char d : digitsOnly) n = n * 10 + (d - '0');
    return n;
}

struct Value {
    double number = missing;
    View text;
    U64 offset = 0;
};

struct Series {
    View type;
    std::vector<double> positions, columns, values;
    std::vector<View> text;
};

struct Run {
    size_t group, first, count;
};

struct Uncertainty {
    U64 offset;
    View first, second;
    double value;
};

struct Sensor {
    Error error;
    Json fields, unknowns, groups, refs;
    View geo, angle;
    unsigned level = 0;
    std::array<Value, std::size(table)> scalars{};
    std::array<bool, 16> present{};
    std::vector<std::array<std::vector<double>, std::size(points)>> pointValues;
    std::vector<Series> times, pixels;
    std::vector<Run> leaderRuns;
    std::vector<Uncertainty> uncertainties;
    std::vector<std::vector<View>> parameters;
    std::array<double, 6> atAnchor{};
    std::array<bool, 6> mentioned{};

    const Value& value(View id) const { return scalars[slot(id)]; }
    double scalar(View id) const { return value(id).number; }

    void unknown(Cursor& c, View path, View raw, bool numeric) {
        unknowns.object();
        unknowns.put("path", path);
        unknowns.put("kind", numeric ? "numeric" : "text");
        unknowns.put("raw", raw);
        unknowns.put("record", c.record);
        unknowns.put("offset", c.at() - raw.size());
        unknowns.end();
    }

    View text(Cursor& c, View key, std::size_t width, bool optional = false,
              std::initializer_list<View> choices = {}) {
        const auto start = c.at();
        auto word = c.text(width, key);
        if (optional && fill(word)) {
            unknown(c, "/" + std::string(key), word, false);
            word = {};
        } else {
            word = trimRight(word);
            if (word.empty() || (optional && fill(word)) || (choices.size() && !oneOf(word, choices)))
                c.fail("InvalidPayload", "Invalid text field", key, start);
        }
        fields.put(key, word);
        return word;
    }

    double numeric(Cursor& c, View key, std::size_t width, char format,
                   double low, double high, bool optional = false) {
        const auto start = c.at();
        const auto word = c.text(width, key);
        fields.key(key);
        if (optional && fill(word)) {
            unknown(c, "/" + std::string(key), word, true);
            fields.null();
            return std::numeric_limits<double>::quiet_NaN();
        }
        double value = 0;
        if (!decimal(word, format, value) || value < low || value > high)
            c.fail("InvalidPayload", "Invalid numeric field", key, start);
        fields.number(value);
        return value;
    }

    void general(Cursor& c) {
        text(c, "sensor", 25);
        text(c, "sensor_uri", 32, true);
        text(c, "platform", 25);
        text(c, "platform_uri", 32, true);
        text(c, "operation_domain", 10, false, {"Airborne","Waterborne","Spaceborne","Ground"});
        level = static_cast<unsigned>(c.integer(1, "content_level"));
        fields.put("content_level", level);
        text(c, "geodetic_system", 5);
        geo = text(c, "geodetic_type", 1, false, {"G","C"});
        text(c, "elevation_datum", 3, false, {"HAE","MSL","AGL"});
        text(c, "length_unit", 2, false, {"SI","EE"});
        angle = text(c, "angular_unit", 3, false, {"DEG","RAD","SMC"});
        const auto first = text(c, "start_date", 8);
        if (!date(first)) c.fail("InvalidPayload", "Invalid start date", "start_date", 140);
        const auto start = numeric(c, "start_time", 14, 'N', 0, 86399.99999999);
        const auto last = text(c, "end_date", 8);
        if (!date(last)) c.fail("InvalidPayload", "Invalid end date", "end_date", 162);
        const auto finish = numeric(c, "end_time", 14, 'N', 0, 86399.99999999);
        const auto n = std::min(first.find('-'), last.find('-'));
        if (last.substr(0, n) < first.substr(0, n))
            c.fail("InvalidPayload", "End date precedes start", "end_date", 162);
        if (n == View::npos && first == last && finish < start)
            c.fail("InvalidPayload", "End time precedes start", "end_time", 170);
        const auto count = c.integer(2, "generation_count");
        fields.put("generation_count", count);
        const auto day = text(c, "generation_date", 8, !count);
        const auto clock = text(c, "generation_time", 10, !count);
        if (count ? !digits(day) || !date(day) : !day.empty())
            c.fail("InvalidPayload", "Invalid generation date", "generation_date", 186);
        if (count ? clock.size() != 10 || !digits(clock.substr(0, 6)) || clock[6] != '.' ||
            !digits(clock.substr(7)) || clock.substr(0, 2) > "23" || clock.substr(2, 2) > "59" ||
            clock.substr(4, 2) > "59" : !clock.empty())
            c.fail("InvalidPayload", "Invalid generation time", "generation_time", 194);
    }


    Value sample(Cursor& c, const Field& f, bool dynamic = false, View pointPath = {}) {
        Value out;
        out.offset = c.at();
        const auto raw = c.text(f.width, f.name);
        if (error) return out;
        if (f.optional && !dynamic && fill(raw)) {
            if (pointPath.empty()) unknown(c, "/" + std::string(f.name), raw, !f.isText());
            else unknown(c, pointPath, raw, true);
        } else if (f.isText()) {
            out.text = dynamic ? raw : trimRight(raw);
            if (!validText(f, trimRight(raw)))
                c.fail("InvalidPayload", "Invalid text field", f.name, out.offset);
        } else if (!number(raw, f, out.number)) {
            c.fail("InvalidPayload", "Invalid sensor value", f.name, out.offset);
        }
        return out;
    }

    // Omitted modules keep their public fields. Only physically encoded
    // all-dash tokens enter the fill audit.
    void module(Cursor& c, size_t id, View name = {}) {
        const bool repeat = c.record != 1;
        const auto marker = c.at();
        const auto included = name.empty() || c.flag(name);
        if (repeat && !name.empty() && included)
            c.fail("InvalidContinuation", "Extra module in continuation", name, marker);
        if (error || (repeat && !included)) return;
        present[id] = included;
        const auto first = std::find_if(std::begin(table), std::end(table), [&](const auto& f) {
            return indexValue(f.id.substr(0, 2)) == id;
        });
        for (auto it = first; it != std::end(table) && !error; ++it) {
            if (it->id.substr(0, 2) != first->id.substr(0, 2)) break;
            const auto f = adjusted(*it, geo, angle);
            auto& stored = scalars[it - std::begin(table)];
            const auto next = included ? sample(c, f) : Value{};
            if (error) return;
            if (repeat) {
                if (next.number != stored.number &&
                    !(std::isnan(next.number) && std::isnan(stored.number)))
                    c.fail("InvalidContinuation", "Repeated context differs", f.name, next.offset);
                continue;
            }
            stored = next;
            if (f.id == "04k") {
                fields.key("transform_param");
                fields.array();
                const auto count = included ? static_cast<size_t>(next.number) : 0;
                for (size_t i = 0; i < count && !error; ++i) {
                    ++it;
                    auto& item = scalars[it - std::begin(table)];
                    item = sample(c, *it);
                    fields.number(item.number);
                }
                fields.close();
                break;
            }
            fields.key(f.name);
            if (f.isText()) fields.text(next.text);
            else fields.number(next.number);
        }
    }

    void fixed(Cursor& c) {
        module(c, 2, "sensor_array");
        module(c, 3, "sensor_calibration");
        module(c, 4, "image_formation");
        module(c, 5);
        module(c, 6);
        module(c, 7, "angles");
        module(c, 8, "unit_vectors");
        module(c, 9, "quaternion");
        module(c, 10, "velocity");
        if (error || c.record != 1) return;
        if (std::isnan(scalar("05a")) &&
            (std::isnan(scalar("05b")) || std::isnan(scalar("05c"))))
            c.fail("InvalidPayload", "Missing reference", "reference_time", value("05a").offset);
        for (auto id : {"07f", "07g", "07h"})
            if (value("07e").text == "Y" && std::isnan(scalar(id)))
                c.fail("InvalidPayload", "Platform angle required", table[slot(id)].name, value(id).offset);
        const bool frame = oneOf(value("04a").text, {"Single Frame", "Single MIDSI"});
        for (auto id : {"04e", "04f", "04i", "04j"}) {
            const auto bound = scalar(oneOf(id, {"04e", "04i"}) ? "04c" : "04d");
            if (present[4] && (scalar(id) > bound ||
                (frame && oneOf(id, {"04e", "04f"}) && scalar(id) != bound)))
                c.fail("InvalidPayload", "Invalid array bounds", table[slot(id)].name, value(id).offset);
        }
        for (size_t i = 0; i < atAnchor.size(); ++i) atAnchor[i] = scalars[slot("06a") + i].number;
    }

    void requirements(Cursor& c) {
        const auto method = value("04a").text;
        const auto scanner = oneOf(method, {"Pushbroom", "Whiskbroom"});
        const auto moving = scanner || oneOf(method, {"Multi-Frame", "Multi-MIDSI"});
        // Same level-8 scanner exception as the MATLAB reader (Z.5.1-1).
        const auto velocity = present[10] || (level == 8 && scanner);
        if ((level % 2 && pointValues.empty()) ||
            (level >= 2 && !(present[2] && present[4])) ||
            (level >= 4 && !(present[7] || present[8] || present[9])) ||
            (level >= 4 && moving && (!velocity || (times.empty() && pixels.empty()))) ||
            (level >= 6 && uncertainties.empty()) || (level >= 8 && !present[3]))
            c.fail("InvalidPayload", "Content level requires more modules", "content_level", 125);
    }

    size_t groupCount(Cursor& c, size_t id, View key) {
        const auto start = c.at();
        const auto count = static_cast<size_t>(c.integer(id < 14 ? 2 : 3, key));
        if (c.record != 1 && ((id == 12) != (count != 0)))
            c.fail("InvalidContinuation", "Expected only time series in continuation", key, start);
        return count;
    }

    size_t samples(Cursor& c, size_t width, size_t stride, View name) {
        const auto n = static_cast<size_t>(c.integer(width, name, 1));
        if (!stride || n > c.left() / stride)
            c.fail("InvalidPayload", "Insufficient sample bytes", name, c.bytes.size());
        return error ? 0 : n;
    }

    void run(const Cursor& c, size_t module, size_t physical, Run data, size_t stride) {
        groups.object();
        groups.put("module", module);
        groups.put("physicalRecord", c.record);
        groups.put("physicalGroup", physical);
        groups.put("logicalGroup", data.group);
        groups.put("firstLogicalSample", data.first);
        groups.put("count", data.count);
        groups.put("offset", c.at());
        groups.put("stride", stride);
        groups.end();
    }

    void numbers(View key, const std::vector<double>& array) {
        fields.key(key);
        fields.array();
        for (const auto x : array) fields.number(x);
        fields.close();
    }

    void pointData(Cursor& c) {
        const auto n = groupCount(c, 11, "point_data");
        if (c.record != 1) return;
        fields.key("point_data");
        fields.array();
        for (size_t k = 0; k < n && !error; ++k) {
            const auto start = c.at();
            const auto name = trimRight(c.text(25, "point_set_type"));
            if (!oneOf(name, {"Sensor Aimpoint", "Image Center", "Image Footprint", "Ground Area",
                             "Ground Points", "Point of Interest", "Area of Interest", "LRF Measurements"}))
                c.fail("InvalidPayload", "Unknown point set", "point_set_type", start);
            const auto count = samples(c, 3, 51, "point_count");
            if (error) return;
            run(c, 11, k + 1, {k + 1, 1, count}, 51);
            auto& data = pointValues.emplace_back();
            for (size_t j = 0; j < count && !error; ++j) {
                for (size_t p = 0; p < data.size(); ++p) {
                    const auto& f = points[p];
                    std::string path;
                    if (f.optional && fill(c.bytes.substr(c.pos, f.width)))
                        path = "/point_data/" + ordinal(k) + "/" + std::string(f.name) + "/" + ordinal(j);
                    data[p].push_back(sample(c, f, false, path).number);
                }
            }
            fields.object();
            fields.put("point_set_type", name);
            for (size_t p = 0; p < data.size(); ++p) numbers(points[p].name, data[p]);
            fields.end();
        }
        fields.close();
    }

    // An explicit sample at the reference pixel (or time when no pixel
    // is supplied) can supersede a field of module 6. A continuation
    // which omits that field must not silently reset its reference state.
    void anchor(const Field& f, bool time, double x, double y, double v) {
        if (f.id.substr(0, 2) != "06") return;
        const auto i = static_cast<size_t>(f.id[2] - 'a');
        mentioned[i] = true;
        const auto pixel = std::isfinite(scalar("05b")) && std::isfinite(scalar("05c"));
        if (pixel ? !time && x == scalar("05b") && y == scalar("05c") :
                    time && x == scalar("05a"))
            atAnchor[i] = v;
    }

    void dynamicData(Cursor& c, bool time) {
        auto& series = time ? times : pixels;
        const auto moduleId = time ? 12 : 13;
        const auto n = groupCount(c, moduleId, time ? "time_stamped_data" : "pixel_referenced_data");
        for (size_t k = 1; k <= n && !error; ++k) {
            const auto key = time ? "time_stamp_type" : "pixel_reference_type";
            const auto start = c.at();
            const auto type = c.text(3, key);
            const auto index = slot(type);
            if (index == std::size(table)) {
                c.fail("InvalidPayload", "Unknown dynamic type", key, start);
                return;
            }
            const auto f = adjusted(table[index], geo, angle);
            const auto stride = f.width + (time ? 12 : 16);
            const auto count = samples(c, 4, stride, time ? "time_stamp_count" : "pixel_reference_count");
            if (error) return;
            auto group = series.size();
            if (time) {
                for (size_t i = 0; i < series.size(); ++i) {
                    if (series[i].type == type) { group = i; break; }
                }
            }
            if (group == series.size()) series.emplace_back().type = type;
            auto& data = series[group];
            const Run location{group + 1, data.positions.size() + 1, count};
            run(c, moduleId, k, location, stride);
            if (c.record == 1 && time) leaderRuns.push_back(location);
            for (size_t j = 0; j < count && !error; ++j) {
                const auto x = time ? sample(c, {"12c", "time_stamp_time", 12}).number
                                    : sample(c, {"13c", "pixel_reference_row", 8}).number;
                const auto y = time ? missing : sample(c, {"13d", "pixel_reference_column", 8}).number;
                const auto item = sample(c, f, true);
                data.positions.push_back(x);
                if (!time) data.columns.push_back(y);
                if (f.isText()) data.text.push_back(item.text);
                else data.values.push_back(item.number);
                anchor(f, time, x, y, item.number);
            }
        }
    }

    void writeSeries(bool time) {
        fields.key(time ? "time_stamped_data" : "pixel_referenced_data");
        fields.array();
        for (const auto& group : time ? times : pixels) {
            fields.object();
            fields.put(time ? "time_stamp_type" : "pixel_reference_type", group.type);
            numbers(time ? "time_stamp_time" : "pixel_reference_row", group.positions);
            if (!time) numbers("pixel_reference_column", group.columns);
            fields.key(time ? "time_stamp_value" : "pixel_reference_value");
            fields.object();
            numbers("numeric", group.values);
            fields.key("text");
            fields.array();
            for (auto row : group.text) fields.text(row);
            fields.close();
            fields.end();
            fields.end();
        }
        fields.close();
    }

    void uncertaintyData(Cursor& c) {
        const auto n = groupCount(c, 14, "uncertainty_data");
        for (size_t k = 0; k < n && !error; ++k) {
            const auto start = c.at();
            const auto first = trimRight(c.text(11, "uncertainty_first_type"));
            auto second = c.text(11, "uncertainty_second_type");
            if (fill(second)) {
                unknown(c, "/uncertainty_data/" + ordinal(k) + "/uncertainty_second_type", second, false);
                second = {};
            } else {
                second = trimRight(second);
                if (second.empty())
                    c.fail("InvalidReference", "Expected second target or dash fill",
                           "uncertainty_second_type", start + 11);
            }
            const auto sigma = sample(c, {"14c", "uncertainty_value", 10, 'E'});
            uncertainties.push_back({start, first, second, sigma.number});
        }
    }

    void additional(Cursor& c) {
        const auto n = groupCount(c, 15, "additional_parameter_data");
        if (c.record != 1) return;
        fields.key("additional_parameter_data");
        fields.array();
        for (size_t k = 1; k <= n && !error; ++k) {
            const auto start = c.at();
            const auto name = trimRight(c.text(25, "parameter_name"));
            if (name.empty()) c.fail("InvalidPayload", "Empty parameter name", "parameter_name", start);
            const auto width = static_cast<size_t>(c.integer(3, "parameter_size", 1));
            const auto count = samples(c, 4, width, "parameter_count");
            if (error) return;
            run(c, 15, k, {k, 1, count}, width);
            fields.object();
            fields.put("parameter_name", name);
            fields.put("parameter_size", width);
            fields.key("parameter_value");
            fields.array();
            auto& rows = parameters.emplace_back();
            for (size_t j = 0; j < count && !error; ++j) {
                const auto row = c.text(width, "parameter_value");
                rows.push_back(row);
                fields.text(row);
            }
            fields.close();
            fields.end();
        }
        fields.close();
    }

    // Resolve in the leader's physical numbering, before any continuation
    // can contribute a sample to the consolidated time series.
    bool loopTarget(View id, size_t& group, size_t& index) const {
        if (!group || !index) return false;
        if (id >= "11c" && id <= "11h" && group <= pointValues.size()) {
            const auto& data = pointValues[group - 1][id[2] - 'c'];
            return index <= data.size() && std::isfinite(data[index - 1]);
        }
        if (oneOf(id, {"12c", "12d"}) && group <= leaderRuns.size()) {
            const auto entry = leaderRuns[group - 1];
            if (index > entry.count) return false;
            group = entry.group;
            index += entry.first - 1;
            return id == "12c" || index <= times[group - 1].values.size();
        }
        if (oneOf(id, {"13c", "13d", "13e"}) && group <= pixels.size()) {
            const auto& data = pixels[group - 1];
            return index <= (id == "13e" ? data.values : data.positions).size();
        }
        if (id == "15d" && group <= parameters.size() && index <= parameters[group - 1].size()) {
            auto raw = trimRight(parameters[group - 1][index - 1]);
            while (!raw.empty() && raw.front() == ' ') raw.remove_prefix(1);
            double number;
            return realNumber(raw, number);
        }
        return false;
    }

    std::string resolve(Cursor& c, size_t entry, View original, U64 offset, bool first) {
        const auto id = original.substr(0, 3);
        const auto index = slot(id);
        const auto dot = original.find('.', 3);
        std::string resolved(original);
        size_t group = 0, item = 0;
        if (dot != View::npos) {
            group = indexValue(original.substr(3, dot - 3));
            item = indexValue(original.substr(dot + 1));
        }
        auto logical = group;
        auto sampleNumber = item;
        // 04k counts transforms. It can appear in a dynamic series but
        // is not a numeric scalar uncertainty target in the public model.
        const bool known = original.size() == 3 && id != "04k" &&
                           index < scalars.size() && std::isfinite(scalars[index].number);
        if (known) {
            // Both group and sample are null.
        } else if (dot != View::npos && loopTarget(id, logical, sampleNumber)) {
            resolved = std::string(id) + ordinal(logical) + "." + ordinal(sampleNumber);
        } else {
            c.fail("InvalidReference", "Expected a known numeric target in the first record",
                   first ? "uncertainty_first_type" : "uncertainty_second_type", offset);
            return {};
        }
        refs.object();
        refs.put("uncertainty", entry);
        refs.put("side", first ? "first" : "second");
        refs.put("originalReference", original);
        refs.put("resolvedReference", resolved);
        refs.put("offset", offset);
        refs.put("physicalRecord", 1);
        refs.optional("physicalGroup", group);
        refs.optional("physicalSample", item);
        refs.optional("logicalGroup", logical);
        refs.optional("logicalSample", sampleNumber);
        refs.end();
        return resolved;
    }

    void resolveUncertainties(Cursor& c) {
        fields.key("uncertainty_data");
        fields.array();
        size_t entry = 0;
        for (const auto& u : uncertainties) {
            const auto a = resolve(c, ++entry, u.first, u.offset, true);
            const auto b = u.second.empty() ? std::string{} : resolve(c, entry, u.second, u.offset + 11, false);
            if (error) return;
            const auto sigma = b.empty() || a == b;
            if (sigma ? u.value < 0 : std::abs(u.value) > 1) {
                c.fail("InvalidPayload", "Invalid standard deviation or correlation",
                       "uncertainty_value", u.offset + 22);
                return;
            }
            fields.object();
            fields.put("uncertainty_first_type", a);
            fields.put("uncertainty_second_type", b);
            fields.key("uncertainty_value");
            fields.number(sigma && u.value == 0 ? 1e-100 : u.value);
            fields.end();
        }
        fields.close();
    }

    void record(Cursor& c) {
        if (c.bytes.size() > 99985)
            c.fail("InvalidPayload", "Payload too large", "cel", 0);
        const bool leader = c.flag("general_data");
        if (error) return;
        if (leader && c.record != 1)
            c.fail("AmbiguousSelection", "Multiple leading records", "general_data", 0);
        if (!leader && c.record == 1)
            c.fail("InvalidContinuation", "Missing leading record", "general_data", 0);
        if (error) return;
        if (leader) general(c);
        if (error) return;
        fixed(c);
        if (error) return;
        mentioned.fill(false);
        pointData(c);
        dynamicData(c, true);
        dynamicData(c, false);
        uncertaintyData(c);
        additional(c);
        if (error) return;
        if (c.left()) c.fail("InvalidPayload", "Trailing payload data", "payload", c.at());
        if (leader) {
            resolveUncertainties(c);
        } else {
            U64 position = 32;
            for (size_t i = 0; i < mentioned.size(); ++i) {
                const auto& f = table[slot("06a") + i];
                if (!mentioned[i] && atAnchor[i] != scalar(f.id))
                    c.fail("InvalidContinuation", "Repeated position conflicts with an earlier sample",
                           f.name, position);
                position += f.width;
            }
        }
    }

    Result decode(const std::vector<View>& payloads) {
        if (payloads.empty()) return {{}, {"InvalidInput","No records","input","records"}};
        fields.object();
        fields.put("cetag","SENSRB");
        fields.key("cel");
        if (payloads.size() == 1) fields.integer(payloads.front().size());
        else fields.null();
        unknowns.array(); groups.array(); refs.array();
        for (size_t i = 0; i < payloads.size(); ++i) {
            Cursor c{payloads[i], error, "sensrb", 0, i + 1};
            record(c);
            if (error) return {{}, error};
        }
        Cursor first{payloads.front(), error, "sensrb", 0, 1};
        requirements(first);
        if (error) return {{}, error};
        writeSeries(true);
        writeSeries(false);

        fields.end();
        unknowns.close(); groups.close(); refs.close();

        Json out;
        out.object();
        out.key("sensor"); out.append(fields);
        out.key("audit"); out.object();
        out.put("schemaVersion", 1);
        out.put("offsetKind", "payload");
        out.key("segment"); out.null();
        out.key("attachment"); out.null();
        out.key("records"); out.array();
        U64 total = 0;
        for (std::size_t i = 0; i < payloads.size(); ++i) {
            out.object();
            out.put("record", i + 1);
            out.put("offset", U64{0});
            out.put("length", payloads[i].size());
            out.end();
            total += payloads[i].size();
        }
        out.close();
        out.put("bytesRead", total);
        out.key("unknowns"); out.append(unknowns);
        out.key("groups"); out.append(groups);
        out.key("references"); out.append(refs);
        out.end(); out.end();
        return {std::move(out.data), {}};
    }
};
} // namespace

Result decodeSensrb(const std::vector<std::string_view>& payloads) {
    return Sensor{}.decode(payloads);
}
} // namespace nfx::metadata
