#pragma once

#include "common.hpp"
#include <array>
#include <cmath>

namespace nfx::metadata::sensor {

using detail::View;
constexpr double infinity = std::numeric_limits<double>::infinity();
constexpr double missing = std::numeric_limits<double>::quiet_NaN();

// Appendix Z field indices. Modules 12 and 13 use the exact widths and
// encodings of the corresponding static fields, without unknown fills.
struct Field {
    View id, name;
    std::size_t width;
    char format = 'N';
    bool optional = false;
    double low = -infinity, high = infinity;

    bool isText() const { return format == 'A' || format == 'D'; }
};

constexpr Field table[] = {
    {"02a", "detection", 20, 'A'},
    {"02b", "row_detectors", 8, 'I', false, 1},
    {"02c", "column_detectors", 8, 'I', false, 1},
    {"02d", "row_metric", 8, 'N', true, 0},
    {"02e", "column_metric", 8, 'N', true, 0},
    {"02f", "focal_length", 8, 'N', true, 0},
    {"02g", "row_fov", 8, 'N', true, 0, 1.5},
    {"02h", "column_fov", 8, 'N', true, 0, 1.5},
    {"02i", "calibrated", 1, 'A'},

    {"03a", "calibration_unit", 2, 'A'},
    {"03b", "principal_point_offset_x", 9, 'N', true},
    {"03c", "principal_point_offset_y", 9, 'N', true},
    {"03d", "radial_distort_1", 12, 'E', true},
    {"03e", "radial_distort_2", 12, 'E', true},
    {"03f", "radial_distort_3", 12, 'E', true},
    {"03g", "radial_distort_limit", 9, 'N', true},
    {"03h", "decent_distort_1", 12, 'E', true},
    {"03i", "decent_distort_2", 12, 'E', true},
    {"03j", "affinity_distort_1", 12, 'E', true},
    {"03k", "affinity_distort_2", 12, 'E', true},
    {"03l", "calibration_date", 8, 'D', true},

    {"04a", "method", 15, 'A'},
    {"04b", "mode", 3, 'A'},
    {"04c", "row_count", 8, 'I', false, 1},
    {"04d", "column_count", 8, 'I', false, 1},
    {"04e", "row_set", 8, 'I', false, 1},
    {"04f", "column_set", 8, 'I', false, 1},
    {"04g", "row_rate", 10},
    {"04h", "column_rate", 10},
    {"04i", "first_pixel_row", 8, 'I', false, 1},
    {"04j", "first_pixel_column", 8, 'I', false, 1},
    {"04k", "transform_count", 1, 'I', false, 0, 8},
    {"04l", "transform_param", 12, 'E'},
    {"04m", "transform_param", 12, 'E'},
    {"04n", "transform_param", 12, 'E'},
    {"04o", "transform_param", 12, 'E'},
    {"04p", "transform_param", 12, 'E'},
    {"04q", "transform_param", 12, 'E'},
    {"04r", "transform_param", 12, 'E'},
    {"04s", "transform_param", 12, 'E'},

    {"05a", "reference_time", 12, 'N', true},
    {"05b", "reference_row", 8, 'N', true},
    {"05c", "reference_column", 8, 'N', true},
    {"06a", "latitude_or_x", 11, 'L', false, -90, 90},
    {"06b", "longitude_or_y", 12, 'O', false, -180, 180},
    {"06c", "altitude_or_z", 11},
    {"06d", "sensor_x_offset", 8},
    {"06e", "sensor_y_offset", 8},
    {"06f", "sensor_z_offset", 8},

    {"07a", "sensor_angle_model", 1, 'I', false, 1, 3},
    {"07b", "sensor_angle_1", 10, 'N', false, -1, 1},
    {"07c", "sensor_angle_2", 9, 'N', false, -0.5, 0.5},
    {"07d", "sensor_angle_3", 10, 'N', false, -1, 1},
    {"07e", "platform_relative", 1, 'A'},
    {"07f", "platform_heading", 9, 'N', true, 0, 2},
    {"07g", "platform_pitch", 9, 'N', true, -0.5, 0.5},
    {"07h", "platform_roll", 10, 'N', true, -1, 1},

    {"08a", "icx_north_or_x", 10, 'N', false, -1, 1},
    {"08b", "icx_east_or_y", 10, 'N', false, -1, 1},
    {"08c", "icx_down_or_z", 10, 'N', false, -1, 1},
    {"08d", "icy_north_or_x", 10, 'N', false, -1, 1},
    {"08e", "icy_east_or_y", 10, 'N', false, -1, 1},
    {"08f", "icy_down_or_z", 10, 'N', false, -1, 1},
    {"08g", "icz_north_or_x", 10, 'N', false, -1, 1},
    {"08h", "icz_east_or_y", 10, 'N', false, -1, 1},
    {"08i", "icz_down_or_z", 10, 'N', false, -1, 1},
    {"09a", "attitude_q1", 10, 'N', false, -1, 1},
    {"09b", "attitude_q2", 10, 'N', false, -1, 1},
    {"09c", "attitude_q3", 10, 'N', false, -1, 1},
    {"09d", "attitude_q4", 10, 'N', false, -1, 1},
    {"10a", "velocity_north_or_x", 9},
    {"10b", "velocity_east_or_y", 9},
    {"10c", "velocity_down_or_z", 9},
};

constexpr Field points[] = {
    {"11c", "p_row", 8}, {"11d", "p_column", 8},
    {"11e", "p_latitude", 10, 'L', true, -90, 90},
    {"11f", "p_longitude", 11, 'O', true, -180, 180},
    {"11g", "p_elevation", 6, 'N', true},
    {"11h", "p_range", 8, 'N', true, 0},
};

constexpr std::size_t slot(View id) {
    for (std::size_t i = 0; i < std::size(table); ++i)
        if (table[i].id == id) return i;
    return std::size(table);
}

// Angular ranges in the table use half turns. Point sets always use
// geodetic coordinates, including when the sensor position is Cartesian.
inline Field adjusted(Field f, View geo, View angle) {
    if (geo == "C" && (f.id == "06a" || f.id == "06b"))
        return {f.id, f.name, f.width};
    if (f.id == "02g" || f.id == "02h" || (f.id >= "07b" && f.id <= "07h")) {
        const double turn = angle == "RAD" ? 3.141592653589793 : angle == "SMC" ? 1.0 : 180.0;
        f.low *= turn;
        f.high *= turn;
    }
    return f;
}

inline bool number(View raw, const Field& f, double& value) {
    if ((f.format == 'I' && !detail::digits(raw)) ||
        !detail::decimal(raw, f.format, value) || value < f.low || value > f.high)
        return false;
    if (f.id == "04k") return value != 1 && value != 3 && value != 7;
    if (f.id == "02d" || f.id == "02e" || f.id == "02f" || f.id == "11h")
        return value > 0;
    return true;
}

} // namespace nfx::metadata::sensor
