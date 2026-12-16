// SPDX-FileCopyrightText: 2026 Kevin Coughlin
//
// SPDX-License-Identifier: MIT

package com.kevintcoughlin.devicepower

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PowerSourceTest {
    @Test
    fun pluggedZeroIsBattery() = assertEquals(PowerSource.BATTERY, PowerSource.fromPlugged(0))

    @Test
    fun anyPlugBitIsExternal() {
        // BATTERY_PLUGGED_AC 1, USB 2, WIRELESS 4, DOCK 8, and combinations.
        for (plugged in listOf(1, 2, 4, 8, 3)) {
            assertEquals("plugged=$plugged", PowerSource.EXTERNAL, PowerSource.fromPlugged(plugged))
        }
    }

    @Test
    fun missingExtraIsUnknown() {
        assertEquals(PowerSource.UNKNOWN, PowerSource.fromPlugged(-1))
        assertEquals(PowerSource.UNKNOWN, PowerSource.fromPlugged(null))
    }

    @Test
    fun aFailedReadKeepsThePreviousSource() {
        assertEquals(PowerSource.BATTERY, PowerSource.afterRead(null, PowerSource.BATTERY))
        assertEquals(PowerSource.EXTERNAL, PowerSource.afterRead(-1, PowerSource.EXTERNAL))
    }

    @Test
    fun aFailedFirstReadIsUnknown() =
        assertEquals(PowerSource.UNKNOWN, PowerSource.afterRead(null, PowerSnapshot().powerSource))

    @Test
    fun aSuccessfulReadReplacesThePreviousSource() {
        assertEquals(PowerSource.EXTERNAL, PowerSource.afterRead(1, PowerSource.BATTERY))
        assertEquals(PowerSource.BATTERY, PowerSource.afterRead(0, PowerSource.EXTERNAL))
    }
}

class TriStateTest {
    @Test
    fun mapsBooleansAndNull() {
        assertEquals(TriState.ON, TriState.of(true))
        assertEquals(TriState.OFF, TriState.of(false))
        assertEquals(TriState.UNKNOWN, TriState.of(null))
    }

    @Test
    fun aFailedReadKeepsThePreviousValue() {
        assertEquals(TriState.ON, TriState.afterRead(null, TriState.ON))
        assertEquals(TriState.UNKNOWN, TriState.afterRead(null, PowerSnapshot().powerSaver))
    }

    @Test
    fun aSuccessfulReadReplacesThePreviousValue() =
        assertEquals(TriState.OFF, TriState.afterRead(false, TriState.ON))
}

class GameModesTest {
    @Test
    fun passesKnownModesOnApi31() {
        for (mode in 0..4) {
            assertEquals(mode, GameModes.normalize(mode, 31))
        }
    }

    @Test
    fun unsupportedBeforeApi31() = assertEquals(GameModes.UNSUPPORTED, GameModes.normalize(2, 30))

    @Test
    fun undocumentedModesAreUnsupported() {
        assertEquals(GameModes.UNSUPPORTED, GameModes.normalize(5, 36))
        assertEquals(GameModes.UNSUPPORTED, GameModes.normalize(-1, 36))
        assertEquals(GameModes.UNSUPPORTED, GameModes.normalize(null, 36))
    }

    @Test
    fun aFailedReadKeepsThePreviousMode() {
        assertEquals(3, GameModes.afterRead(null, 36, 3))
        assertEquals(GameModes.UNSUPPORTED, GameModes.afterRead(null, 36, PowerSnapshot().gameMode))
    }

    @Test
    fun aSuccessfulReadReplacesThePreviousMode() {
        assertEquals(1, GameModes.afterRead(1, 36, 3))
        assertEquals("an undocumented mode is a reading", GameModes.UNSUPPORTED, GameModes.afterRead(9, 36, 3))
    }

    @Test
    fun nothingIsKeptBeforeApi31() = assertEquals(GameModes.UNSUPPORTED, GameModes.afterRead(null, 30, 3))
}

class ThermalStatusTest {
    @Test
    fun passesKnownStatusesOnApi29() {
        for (status in 0..6) {
            assertEquals(status, ThermalStatus.normalize(status, 29))
        }
    }

    @Test
    fun unknownBeforeApi29() = assertEquals(ThermalStatus.UNKNOWN, ThermalStatus.normalize(0, 28))

    @Test
    fun undocumentedStatusesAreUnknown() {
        assertEquals(ThermalStatus.UNKNOWN, ThermalStatus.normalize(7, 36))
        assertEquals(ThermalStatus.UNKNOWN, ThermalStatus.normalize(-2, 36))
        assertEquals(ThermalStatus.UNKNOWN, ThermalStatus.normalize(null, 36))
    }

    @Test
    fun aFailedReadKeepsThePreviousStatus() =
        assertEquals(3, ThermalStatus.afterRead(null, 36, 3))

    @Test
    fun aFailedFirstReadIsUnknown() =
        assertEquals(ThermalStatus.UNKNOWN, ThermalStatus.afterRead(null, 36, PowerSnapshot().thermalStatus))

    @Test
    fun aSuccessfulReadReplacesThePreviousStatus() {
        assertEquals(0, ThermalStatus.afterRead(0, 36, 3))
        assertEquals("an undocumented status is a reading", ThermalStatus.UNKNOWN, ThermalStatus.afterRead(7, 36, 3))
    }

    @Test
    fun nothingIsKeptBeforeApi29() = assertEquals(ThermalStatus.UNKNOWN, ThermalStatus.afterRead(null, 28, 3))
}

class RefreshRatesTest {
    private fun mode(w: Int, h: Int, rate: Float, vararg alternatives: Float) =
        DisplayModeSpec(w, h, rate, alternatives.toList())

    @Test
    fun pixelStyleModesAtTheCurrentResolution() {
        val current = mode(1080, 2424, 120.00001f)
        val modes = listOf(
            mode(1080, 2424, 60.000004f),
            current,
            mode(1344, 2992, 60f),
            mode(1344, 2992, 120f),
        )
        assertArrayEquals(
            floatArrayOf(60.000004f, 120.00001f),
            RefreshRates.atResolution(current, modes),
            0f,
        )
    }

    @Test
    fun alternativeRatesAreIncluded() {
        val current = mode(1080, 2340, 90f, 60f, 45f)
        assertArrayEquals(
            floatArrayOf(45f, 60f, 90f),
            RefreshRates.atResolution(current, listOf(current)),
            0f,
        )
    }

    @Test
    fun aFixedPanelIsOneRate() {
        // Galaxy A16 and Lenovo TB336FU, as apps see them.
        val current = mode(1080, 2340, 90f)
        assertArrayEquals(floatArrayOf(90f), RefreshRates.atResolution(current, listOf(current)), 0f)
    }

    @Test
    fun theCurrentModeCountsEvenIfUnlisted() {
        val current = mode(800, 1280, 90f)
        assertArrayEquals(floatArrayOf(90f), RefreshRates.atResolution(current, emptyList()), 0f)
    }

    @Test
    fun duplicatesAndGarbageAreDropped() {
        val current = mode(100, 100, 60f, 60f, Float.NaN, -1f, 0f, Float.POSITIVE_INFINITY)
        val modes = listOf(current, mode(100, 100, 60.001f), mode(100, 100, 59.94f))
        assertArrayEquals(floatArrayOf(60f), RefreshRates.atResolution(current, modes), 0f)
    }

    @Test
    fun pixel10AlternativesDoNotDuplicateOtherModes() {
        // As a Pixel 10 reports them: each mode lists the other as an
        // alternative, with float noise. Seen as [60, 120, 120] on device.
        val sixty = mode(1080, 2424, 60.0000038f, 120.0000076f)
        val oneTwenty = mode(1080, 2424, 120.0000076f, 60.0000038f)
        assertArrayEquals(
            floatArrayOf(60.0000038f, 120.0000076f),
            RefreshRates.atResolution(sixty, listOf(sixty, oneTwenty)),
            0f,
        )
    }

    @Test
    fun ratesWithinHalfAHertzAreOne() {
        val current = mode(1, 1, 90f, 89.7f, 90.4f, 89.4f)
        assertArrayEquals(floatArrayOf(89.4f, 90f), RefreshRates.atResolution(current, emptyList()), 0f)
    }

    @Test
    fun noCurrentModeIsUnknown() =
        assertEquals(0, RefreshRates.atResolution(null, listOf(mode(1, 1, 60f))).size)

    @Test
    fun aFailedReadKeepsThePreviousRates() {
        assertEquals(listOf(60f, 120f), RefreshRates.ratesAfterRead(null, listOf(60f, 120f)))
    }

    @Test
    fun anEmptyReadReplacesThePreviousRates() {
        assertEquals(emptyList<Float>(), RefreshRates.ratesAfterRead(FloatArray(0), listOf(60f, 120f)))
    }

    @Test
    fun aSuccessfulReadReplacesThePreviousRates() {
        assertEquals(listOf(90f), RefreshRates.ratesAfterRead(floatArrayOf(90f), listOf(60f)))
    }
}

class DisplaySubscriptionTest {
    @Test
    fun explicitFilterStartsAtApi36() {
        assertFalse(DisplaySubscription.usesExplicitFilter(35))
        assertFalse(DisplaySubscription.usesExplicitFilter(DisplaySubscription.EXPLICIT_SDK - 1))
        assertTrue(DisplaySubscription.usesExplicitFilter(DisplaySubscription.EXPLICIT_SDK))
        assertTrue(DisplaySubscription.usesExplicitFilter(36))
    }

    @Test
    fun explicitMaskIncludesRefreshRateAndNotDisplayState() {
        val mask = DisplaySubscription.explicitMask()
        assertEquals(
            DisplaySubscription.ADDED or DisplaySubscription.REMOVED or
                DisplaySubscription.CHANGED or DisplaySubscription.REFRESH_RATE,
            mask,
        )
        assertTrue((mask and DisplaySubscription.REFRESH_RATE) != 0L)
        assertEquals(0L, mask and DisplaySubscription.STATE)
        // API 36 DisplayManager.EVENT_TYPE_* values. The plugin passes those
        // constants and checks they still equal this mask.
        assertEquals(1L, DisplaySubscription.ADDED)
        assertEquals(2L, DisplaySubscription.REMOVED)
        assertEquals(4L, DisplaySubscription.CHANGED)
        assertEquals(8L, DisplaySubscription.REFRESH_RATE)
        assertEquals(16L, DisplaySubscription.STATE)
    }
}

class DisplayEventsTest {
    @Test
    fun aCallbackForAnotherDisplayIsIgnored() {
        var reads = 0
        val result = DisplayEvents.ratesAfterEvent(2, 1) {
            reads += 1
            floatArrayOf(60f)
        }
        assertNull(result)
        assertEquals(0, reads)
    }

    @Test
    fun unknownDisplayIsIgnored() {
        assertNull(DisplayEvents.ratesAfterEvent(1, null) { floatArrayOf(60f) })
    }

    @Test
    fun ourDisplayPublishesTheReadList() {
        assertEquals(
            listOf(60f, 120f),
            DisplayEvents.ratesAfterEvent(7, 7) { floatArrayOf(60f, 120f) },
        )
    }

    @Test
    fun aFailedReadLeavesThePreviousListAlone() {
        assertNull(DisplayEvents.ratesAfterEvent(3, 3) { null })
    }

    @Test
    fun anEmptyReadIsARealUpdate() {
        assertEquals(emptyList<Float>(), DisplayEvents.ratesAfterEvent(3, 3) { FloatArray(0) })
    }
}

class FrameRateVoteTest {
    @Test
    fun acceptsRatesAndWithdrawal() {
        assertEquals(120f, FrameRateVote.sanitize(120f))
        assertEquals(30f, FrameRateVote.sanitize(30f))
        assertEquals(0f, FrameRateVote.sanitize(0f))
    }

    @Test
    fun refusesGarbage() {
        for (rate in listOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, -1f, 1000.5f)) {
            assertNull("rate=$rate", FrameRateVote.sanitize(rate))
        }
    }

    @Test
    fun theVoteStartsAtAndroid11() {
        assertFalse("Android 10", FrameRateVote.canVote(29))
        assertFalse(FrameRateVote.canVote(FrameRateVote.MIN_SDK - 1))
        assertTrue("Android 11", FrameRateVote.canVote(FrameRateVote.MIN_SDK))
        assertTrue("Android 11", FrameRateVote.canVote(30))
        assertTrue("Android 12", FrameRateVote.canVote(31))
        assertTrue("Android 17", FrameRateVote.canVote(37))
        assertFalse("an unreadable level", FrameRateVote.canVote(0))
    }

    @Test
    fun theStrategyArgumentStartsAtAndroid12() {
        // API levels of Surface.setFrameRate(float, int) and of the overload
        // with a change strategy; the plugin gates each call on these.
        assertEquals(30, FrameRateVote.MIN_SDK)
        assertEquals(31, FrameRateVote.STRATEGY_SDK)
        assertTrue(
            "every level with the strategy can vote",
            FrameRateVote.canVote(FrameRateVote.STRATEGY_SDK),
        )
    }
}

class PowerSnapshotTest {
    @Test
    fun diffsAreGroupedBySignal() {
        val base = PowerSnapshot()
        assertTrue(base.copy(powerSource = PowerSource.BATTERY).powerDiffers(base))
        assertTrue(base.copy(powerSaver = TriState.ON).powerDiffers(base))
        assertFalse(base.copy(gameMode = 2).powerDiffers(base))
        assertTrue(base.copy(gameMode = 2).gameModeDiffers(base))
        assertTrue(base.copy(thermalStatus = 3).thermalDiffers(base))
        assertTrue(base.copy(refreshRates = listOf(60f)).refreshRatesDiffer(base))
        assertFalse(base.copy().refreshRatesDiffer(base))
    }
}
