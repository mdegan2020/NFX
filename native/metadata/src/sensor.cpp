#include "common.hpp"
#include <cmath>
#include <initializer_list>

namespace nfx::metadata {
namespace {
using namespace detail;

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

struct Sensor {
    Error error;
    Json fields, unknowns, groups, refs;
    View geo, angle;
    unsigned level = 0;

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

    void basic(Cursor& c) {
        auto absent = [&](View name, View key) {
            if (c.flag(name)) c.fail("UnsupportedFeature", "Optional module in basic reader", key, c.pos - 1);
        };
        absent("sensor_array", "detection");
        absent("sensor_calibration", "calibration_unit");
        absent("image_formation", "method");
        constexpr double inf = std::numeric_limits<double>::infinity();
        const auto time = numeric(c, "reference_time", 12, 'N', -inf, inf, true);
        const auto row = numeric(c, "reference_row", 8, 'N', -inf, inf, true);
        const auto col = numeric(c, "reference_column", 8, 'N', -inf, inf, true);
        if (std::isnan(time) && (std::isnan(row) || std::isnan(col)))
            c.fail("InvalidPayload", "Missing reference", "reference_time", 207);
        const bool geodetic = geo == "G";
        numeric(c, "latitude_or_x", 11, geodetic ? 'L' : 'N', geodetic ? -90 : -inf, geodetic ? 90 : inf);
        numeric(c, "longitude_or_y", 12, geodetic ? 'O' : 'N', geodetic ? -180 : -inf, geodetic ? 180 : inf);
        numeric(c, "altitude_or_z", 11, 'N', -inf, inf);
        for (auto key : {"sensor_x_offset","sensor_y_offset","sensor_z_offset"})
            numeric(c, key, 8, 'N', -inf, inf);
        for (auto key : {"angles","unit_vectors","quaternion","velocity"}) absent(key, key);
        if (level)
            c.fail("UnsupportedFeature", "Nonzero content level", "content_level", 125);
        auto noGroups = [&](std::size_t width, View key) {
            const auto start = c.at();
            if (c.integer(width, key)) c.fail("UnsupportedFeature", "Repeating group", key, start);
        };
        noGroups(2, "point_data");
        noGroups(2, "time_stamped_data");
        noGroups(2, "pixel_referenced_data");
        noGroups(3, "uncertainty_data");
        noGroups(3, "additional_parameter_data");
        for (auto key : {"detection","calibrated","calibration_unit","calibration_date",
                         "method","mode","platform_relative"})
            fields.put(key, "");
        for (auto key : {
            "row_detectors","column_detectors","row_metric","column_metric","focal_length",
            "row_fov","column_fov","principal_point_offset_x","principal_point_offset_y",
            "radial_distort_1","radial_distort_2","radial_distort_3","radial_distort_limit",
            "decent_distort_1","decent_distort_2","affinity_distort_1","affinity_distort_2",
            "row_count","column_count","row_set","column_set","row_rate","column_rate",
            "first_pixel_row","first_pixel_column","sensor_angle_model","sensor_angle_1",
            "sensor_angle_2","sensor_angle_3","platform_heading","platform_pitch","platform_roll",
            "icx_north_or_x","icx_east_or_y","icx_down_or_z","icy_north_or_x","icy_east_or_y",
            "icy_down_or_z","icz_north_or_x","icz_east_or_y","icz_down_or_z","attitude_q1",
            "attitude_q2","attitude_q3","attitude_q4","velocity_north_or_x","velocity_east_or_y",
            "velocity_down_or_z"}) { fields.key(key); fields.null(); }
        for (auto key : {"transform_param","point_data","time_stamped_data","pixel_referenced_data",
                         "uncertainty_data","additional_parameter_data"}) {
            fields.key(key); fields.array(); fields.close();
        }
    }

    Result decode(const std::vector<View>& payloads) {
        if (payloads.empty()) return {{}, {"InvalidInput","No records","input","records"}};
        if (payloads.size() != 1)
            return {{}, {"UnsupportedFeature","Multiple records","sensrb","records",0,2}};
        fields.object();
        fields.put("cetag","SENSRB");
        fields.put("cel", payloads.front().size());
        unknowns.array(); groups.array(); refs.array();
        Cursor c{payloads.front(), error, "sensrb", 0, 1};
        if (c.bytes.size() > 99985)
            c.fail("InvalidPayload","Payload too large","cel",0);
        if (!c.flag("general_data"))
            c.fail("InvalidContinuation","Missing leading record","general_data",0);
        general(c);
        if (!error) basic(c);
        if (c.left()) c.fail("InvalidPayload","Trailing payload data","payload",c.at());
        if (error) return {{}, error};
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
