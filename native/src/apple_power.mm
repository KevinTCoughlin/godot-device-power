// SPDX-FileCopyrightText: 2026 Kevin Coughlin
//
// SPDX-License-Identifier: MIT

// The macOS and iOS reads. Built only for platform=macos and platform=ios
// (see native/SConstruct).
//
// macOS power source: IOPSGetProvidingPowerSourceType on an
// IOPSCopyPowerSourcesInfo snapshot. No extra permission or entitlement is
// needed.
//   - "AC Power" is external power, also when the battery is not charging (a
//     charge limit, or Optimized Battery Charging holding at 80%). A Mac with
//     no battery at all reports AC Power, so a desktop is external.
//   - "Battery Power" is the battery.
//   - "UPS Power", or anything else, is the platform's unknown: the addon does
//     not guess whether a desktop on a UPS should save power.
// A snapshot that cannot be taken is a failed read (valid false), which the
// addon answers with its last good value.
//
// iOS power source: UIDevice.batteryState, with batteryMonitoringEnabled
// turned on by the first read (it is off by default, and batteryState is
// Unknown while it is off). No permission or entitlement is needed.
//   - Charging and Full are external power: plugged in, whether or not the
//     battery is gaining charge.
//   - Unplugged is the battery.
//   - Unknown (monitoring not yet on, or the Simulator) is the platform's
//     unknown.
// UIDevice is main-thread API. Godot runs its main loop on the main thread on
// iOS, so the addon's reads are made there; a read from any other thread is
// reported as a failed one (the addon keeps its last good value) rather than
// touching UIKit off the main thread.
//
// Battery saver, both: NSProcessInfo.isLowPowerModeEnabled. macOS 12 and
// later; earlier releases have no Low Power Mode on the Mac, so it is reported
// off. Every iOS release Godot 4.7 supports has it.
//
// Thermal state, both: NSProcessInfo.thermalState (nominal, fair, serious,
// critical; macOS 10.10.3 and iOS 11 and later), passed through as is.
// power_status.cpp maps it onto Android's ThermalStatus, where it can be unit
// tested. It needs no permission, and NSProcessInfo is safe on any thread.

#include "platform_power.h"

#include <TargetConditionals.h>

#if TARGET_OS_OSX || TARGET_OS_IOS
#import <Foundation/Foundation.h>

namespace {

// NSProcessInfoThermalState's raw value, 0 nominal to 3 critical.
int apple_thermal_state() {
	@autoreleasepool {
		return static_cast<int>([[NSProcessInfo processInfo] thermalState]);
	}
}

} // namespace
#endif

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
	out.thermal_state = apple_thermal_state();
	return out;
}
#endif

#if TARGET_OS_IOS
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

RawSystemPower read_apple_power() {
	if (![NSThread isMainThread]) {
		return {};
	}
	RawSystemPower out;
	out.valid = true;
	@autoreleasepool {
		UIDevice *device = [UIDevice currentDevice];
		if (!device.batteryMonitoringEnabled) {
			device.batteryMonitoringEnabled = YES;
		}
		switch (device.batteryState) {
			case UIDeviceBatteryStateCharging:
			case UIDeviceBatteryStateFull:
				out.ac_line = 1;
				break;
			case UIDeviceBatteryStateUnplugged:
				out.ac_line = 0;
				break;
			default:
				// Unknown: ac_line and battery_flag stay 255, so the read is
				// the platform's unknown, not a device without a battery.
				break;
		}
		out.saver_flag = [[NSProcessInfo processInfo] isLowPowerModeEnabled] ? 1 : 0;
	}
	out.thermal_state = apple_thermal_state();
	return out;
}
#endif
