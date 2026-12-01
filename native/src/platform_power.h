// SPDX-FileCopyrightText: 2026 Kevin Coughlin
//
// SPDX-License-Identifier: MIT

#pragma once

#include "power_status.h"

// The platform read. On Windows this is GetSystemPowerStatus. On macOS it is
// IOKit's providing power source and Low Power Mode, and on iOS UIDevice's
// battery state and Low Power Mode (both in apple_power.mm).
// Everywhere else the read is unsupported and returns an invalid status.
//
// valid must be false only when the platform call itself failed: the addon
// keeps its last good value for that, and reports a valid read's unknown as
// unknown.

RawSystemPower read_platform_power();

// True when this binary contains a platform read we are willing to ship:
// Windows, macOS and iOS. The Linux build returns false so loading the
// library on a CI runner does not pretend to know the battery.
bool platform_power_is_supported();
