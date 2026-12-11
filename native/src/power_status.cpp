// SPDX-FileCopyrightText: 2026 Kevin Coughlin
//
// SPDX-License-Identifier: MIT

#include "power_status.h"

namespace {

constexpr int kSourceUnknown = -1;
constexpr int kSourceBattery = 0;
constexpr int kSourceExternal = 1;
constexpr int kSaverOff = 0;
constexpr int kSaverOn = 1;
constexpr int kNoBattery = 128;

// Apple's NSProcessInfoThermalState onto Android's ThermalStatus. Apple's
// energy guide asks apps to defer background work at fair and to cut CPU and
// GPU work, such as the frame rate, from serious. So fair is Light, which the
// addon does not cap, and serious and critical are Severe and Critical, both
// capped to battery_mode_fps. Nothing maps to Moderate.
int thermal_status_from_apple(int p_state) {
	switch (p_state) {
		case 0: // nominal
			return 0; // THERMAL_STATUS_NONE
		case 1: // fair
			return 1; // THERMAL_STATUS_LIGHT
		case 2: // serious
			return 3; // THERMAL_STATUS_SEVERE
		case 3: // critical
			return 4; // THERMAL_STATUS_CRITICAL
		default:
			return -1;
	}
}

} // namespace

PowerReading interpret_system_power(RawSystemPower in) {
	PowerReading out;
	if (!in.valid) {
		return out;
	}
	out.valid = true;
	out.saver = (in.saver_flag & 1) != 0 ? kSaverOn : kSaverOff;
	out.thermal = thermal_status_from_apple(in.thermal_state);

	const bool no_battery = (in.battery_flag & kNoBattery) != 0 && in.battery_flag != 255;
	if (in.ac_line == 1) {
		// Plugged in, whether or not the pack is gaining charge.
		out.source = kSourceExternal;
	} else if (in.ac_line == 0) {
		out.source = kSourceBattery;
	} else if (no_battery) {
		// AC line unknown, and the machine reports no battery. A desktop.
		out.source = kSourceExternal;
	} else {
		out.source = kSourceUnknown;
	}
	return out;
}
