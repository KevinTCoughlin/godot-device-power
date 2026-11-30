// SPDX-FileCopyrightText: 2026 Kevin Coughlin
//
// SPDX-License-Identifier: MIT

// The macOS read. Built only for platform=macos (see native/SConstruct).
//
// Power source: IOPSGetProvidingPowerSourceType on an IOPSCopyPowerSourcesInfo
// snapshot. No extra permission or entitlement is needed.
//   - "AC Power" is external power, also when the battery is not charging (a
//     charge limit, or Optimized Battery Charging holding at 80%). A Mac with
//     no battery at all reports AC Power, so a desktop is external.
//   - "Battery Power" is the battery.
//   - "UPS Power", or anything else, is the platform's unknown: the addon does
//     not guess whether a desktop on a UPS should save power.
// A snapshot that cannot be taken is a failed read (valid false), which the
// addon answers with its last good value.
//
// Battery saver: NSProcessInfo.isLowPowerModeEnabled, macOS 12 and later.
// Earlier releases have no Low Power Mode on the Mac, so it is reported off.
//
// Thermal state (NSProcessInfo.thermalState: nominal / fair / serious /
// critical) is deliberately not mapped onto Android's ThermalStatus. The
// numbers are a different scale, and this addon does not guess one from the
// other. get_thermal_status() stays unknown on the Mac.
//
// iOS is not built. Its read would be UIDevice.batteryState (with
// batteryMonitoringEnabled) and the same Low Power Mode flag, but nothing here
// has been loaded on an iPhone, so iOS stays on the null backend.

#include "platform_power.h"

#include <TargetConditionals.h>

#if TARGET_OS_OSX
#import <Foundation/Foundation.h>

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/ps/IOPSKeys.h>
#include <IOKit/ps/IOPowerSources.h>

namespace {

bool equals(CFStringRef p_value, CFStringRef p_expected) {
	return p_value != nullptr && CFStringCompare(p_value, p_expected, 0) == kCFCompareEqualTo;
}

bool low_power_mode_enabled() {
	@autoreleasepool {
		if (@available(macOS 12.0, *)) {
			return [[NSProcessInfo processInfo] isLowPowerModeEnabled];
		}
	}
	return false;
}

} // namespace

RawSystemPower read_apple_power() {
	CFTypeRef snapshot = IOPSCopyPowerSourcesInfo();
	if (snapshot == nullptr) {
		return {};
	}
	RawSystemPower out;
	out.valid = true;
	// Not owned: it lives as long as the snapshot.
	CFStringRef providing = IOPSGetProvidingPowerSourceType(snapshot);
	if (equals(providing, CFSTR(kIOPMACPowerKey))) {
		out.ac_line = 1;
	} else if (equals(providing, CFSTR(kIOPMBatteryPowerKey))) {
		out.ac_line = 0;
	}
	// Otherwise ac_line and battery_flag stay 255: unknown, and not mistaken
	// for a machine without a battery.
	CFRelease(snapshot);
	out.saver_flag = low_power_mode_enabled() ? 1 : 0;
	return out;
}
#endif
