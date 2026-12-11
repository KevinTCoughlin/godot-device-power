// SPDX-FileCopyrightText: 2026 Kevin Coughlin
//
// SPDX-License-Identifier: MIT

#pragma once

// What GetSystemPowerStatus (and the macOS read, translated) report, before it is
// turned into the addon's PowerSource / battery-saver values. No Godot and
// no platform headers, so the host test can compile it.

struct RawSystemPower {
	bool valid = false;
	// 0 offline, 1 online, 255 unknown. Any other value is treated as unknown.
	int ac_line = 255;
	// SYSTEM_POWER_STATUS.BatteryFlag. Bit 128 means no battery. 255 means
	// the battery status itself is unknown.
	int battery_flag = 255;
	// SYSTEM_POWER_STATUS.SystemStatusFlag. Bit 0 is battery saver.
	int saver_flag = 0;
	// NSProcessInfo.thermalState on macOS and iOS: 0 nominal, 1 fair,
	// 2 serious, 3 critical. -1 where the platform has no such read (Windows),
	// and any other value is treated the same way.
	int thermal_state = -1;
};

struct PowerReading {
	// Whether the platform read succeeded. False is a failed read, which the
	// addon answers with its last good value; true with source -1 is the
	// platform's own "unknown" (an AC line of 255 with a battery). Both have
	// source and saver at -1, so only this field tells them apart.
	bool valid = false;
	// DevicePower.PowerSource: -1 unknown, 0 battery, 1 external.
	int source = -1;
	// -1 unknown, 0 off, 1 on. A failed read is unknown; a successful read
	// is always off or on, because the flag is part of the same struct.
	int saver = -1;
	// DevicePower.ThermalStatus, Android's PowerManager numbering: -1 unknown,
	// 0 none, 1 light, 3 severe, 4 critical. Only Apple's thermal state sets
	// it; see interpret_system_power.
	int thermal = -1;
};

PowerReading interpret_system_power(RawSystemPower in);
