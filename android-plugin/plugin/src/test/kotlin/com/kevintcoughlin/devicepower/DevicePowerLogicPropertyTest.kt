// SPDX-FileCopyrightText: 2026 Kevin Coughlin
//
// SPDX-License-Identifier: MIT

package com.kevintcoughlin.devicepower

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Random

// Seeded random loops over the pure logic. Each failure message names the
// step, and the seed is fixed, so a failure reproduces.

private const val STEPS = 5000

/** Ints a binder or a broadcast extra could hand back, odd ones included. */
private fun Random.hostileInt(): Int? = when (nextInt(6)) {
    0 -> null
    1 -> Int.MIN_VALUE
    2 -> Int.MAX_VALUE
    3 -> nextInt(9) - 2
    else -> nextInt()
}

/** Floats a display mode could report, garbage included. */
private fun Random.hostileRate(): Float = when (nextInt(10)) {
    0 -> Float.NaN
    1 -> Float.POSITIVE_INFINITY
    2 -> Float.NEGATIVE_INFINITY
    3 -> -nextFloat() * 120f
    4 -> 0f
    5 -> -0f
    6 -> Float.MIN_VALUE
    else -> listOf(24f, 30f, 48f, 59.94f, 60f, 60.0000038f, 72f, 90f, 120f, 120.0000076f, 144f, 165f)
        .let { it[nextInt(it.size)] } + (nextFloat() - 0.5f) * nextInt(2)
}

class PowerSourcePropertyTest {
    @Test
    fun pluggedAlwaysMapsIntoRangeAndAFailedReadKeepsThePrevious() {
        val random = Random(1216)
        repeat(STEPS) { step ->
            val plugged = random.hostileInt()
            val previous = listOf(PowerSource.UNKNOWN, PowerSource.BATTERY, PowerSource.EXTERNAL)[random.nextInt(3)]
            val fresh = PowerSource.fromPlugged(plugged)
            assertTrue("step $step: $plugged gave $fresh", fresh in PowerSource.UNKNOWN..PowerSource.EXTERNAL)
            val after = PowerSource.afterRead(plugged, previous)
            val expected = when {
                plugged == null || plugged < 0 -> previous
                plugged == 0 -> PowerSource.BATTERY
                else -> PowerSource.EXTERNAL
            }
            assertEquals("step $step: plugged=$plugged previous=$previous", expected, after)
        }
    }
}

class StatusPropertyTest {
    @Test
    fun thermalStatusIsAlwaysInRangeAndKeptOnlyOnAFailedRead() {
        val random = Random(29)
        repeat(STEPS) { step ->
            val status = random.hostileInt()
            val sdk = 24 + random.nextInt(14)
            val previous = random.nextInt(8) - 1
            val after = ThermalStatus.afterRead(status, sdk, previous)
            val where = "step $step: status=$status sdk=$sdk previous=$previous"
            when {
                sdk < 29 -> assertEquals(where, ThermalStatus.UNKNOWN, after)
                status == null -> assertEquals(where, previous, after)
                status in 0..6 -> assertEquals(where, status, after)
                else -> assertEquals(where, ThermalStatus.UNKNOWN, after)
            }
        }
    }

    @Test
    fun gameModeIsAlwaysInRangeAndKeptOnlyOnAFailedRead() {
        val random = Random(31)
        repeat(STEPS) { step ->
            val mode = random.hostileInt()
            val sdk = 24 + random.nextInt(14)
            val previous = random.nextInt(5)
            val after = GameModes.afterRead(mode, sdk, previous)
            val where = "step $step: mode=$mode sdk=$sdk previous=$previous"
            when {
                sdk < 31 -> assertEquals(where, GameModes.UNSUPPORTED, after)
                mode == null -> assertEquals(where, previous, after)
                mode in 0..4 -> assertEquals(where, mode, after)
                else -> assertEquals(where, GameModes.UNSUPPORTED, after)
            }
        }
    }

    @Test
    fun theTriStateIsKeptOnlyOnAFailedRead() {
        for (previous in TriState.UNKNOWN..TriState.ON) {
            assertEquals(previous, TriState.afterRead(null, previous))
            assertEquals(TriState.ON, TriState.afterRead(true, previous))
            assertEquals(TriState.OFF, TriState.afterRead(false, previous))
        }
    }
}

class RefreshRatesPropertyTest {
    private fun Random.mode(width: Int, height: Int) = DisplayModeSpec(
        width = width,
        height = height,
        refreshRate = hostileRate(),
        alternativeRates = List(nextInt(4)) { hostileRate() },
    )

    @Test
    fun theListIsSortedUsableDistinctAndCoversEveryRateAtTheResolution() {
        val random = Random(2424)
        val sizes = listOf(1080 to 2424, 1344 to 2992, 1080 to 2340)
        repeat(STEPS) { step ->
            val (width, height) = sizes[random.nextInt(sizes.size)]
            val current = random.mode(width, height)
            val modes = List(random.nextInt(6)) {
                val (w, h) = sizes[random.nextInt(sizes.size)]
                random.mode(w, h)
            }
            val rates = RefreshRates.atResolution(current, modes)
            val where = "step $step: current=$current modes=$modes rates=${rates.toList()}"
            val atResolution = (listOf(current) + modes)
                .filter { it.width == width && it.height == height }
                .flatMap { listOf(it.refreshRate) + it.alternativeRates }
                .filter { it.isFinite() && it > 0f }
            for (index in rates.indices) {
                val rate = rates[index]
                assertTrue("$where: $rate unusable", rate.isFinite() && rate > 0f)
                assertTrue("$where: $rate not offered at this size", atResolution.any { it == rate })
                if (index > 0) {
                    assertTrue("$where: not ascending", rates[index - 1] < rate)
                    assertTrue(
                        "$where: ${rates[index - 1]} and $rate are one rate",
                        rate - rates[index - 1] >= RefreshRates.SAME_RATE_HZ,
                    )
                }
            }
            for (rate in atResolution) {
                assertTrue(
                    "$where: $rate is not covered",
                    rates.any { kotlin.math.abs(it - rate) < RefreshRates.SAME_RATE_HZ },
                )
            }
            // The current mode's own rate is always on the list when usable.
            val own = current.refreshRate
            if (own.isFinite() && own > 0f) {
                assertTrue("$where: own rate $own missing", rates.any { kotlin.math.abs(it - own) < RefreshRates.SAME_RATE_HZ })
            }
        }
    }

    @Test
    fun aFailedReadNeverChangesTheList() {
        val random = Random(7)
        repeat(1000) { step ->
            val previous = List(random.nextInt(4)) { random.hostileRate() }
            assertEquals("step $step", previous, RefreshRates.ratesAfterRead(null, previous))
            val read = FloatArray(random.nextInt(4)) { random.hostileRate() }
            assertEquals("step $step", read.toList(), RefreshRates.ratesAfterRead(read, previous))
        }
    }

    @Test
    fun displayEventsForAnotherDisplayNeverRead() {
        val random = Random(36)
        repeat(1000) { step ->
            val ours = if (random.nextInt(4) == 0) null else random.nextInt(3)
            val event = random.nextInt(3)
            var reads = 0
            val result = DisplayEvents.ratesAfterEvent(event, ours) {
                reads++
                if (random.nextBoolean()) null else floatArrayOf(60f)
            }
            if (ours == null || event != ours) {
                assertEquals("step $step: read for display $event, ours $ours", 0, reads)
                assertEquals("step $step", null, result)
            } else {
                assertEquals("step $step", 1, reads)
            }
        }
    }
}

class FrameRateVotePropertyTest {
    @Test
    fun sanitizeKeepsTheRateOrRefusesIt() {
        val random = Random(30)
        repeat(STEPS) { step ->
            val rate = when (random.nextInt(4)) {
                0 -> random.hostileRate()
                1 -> Float.fromBits(random.nextInt())
                2 -> FrameRateVote.MAX_RATE + (random.nextFloat() - 0.5f) * 2f
                else -> random.nextFloat() * 2000f - 500f
            }
            val sane = FrameRateVote.sanitize(rate)
            val acceptable = rate.isFinite() && rate >= 0f && rate <= FrameRateVote.MAX_RATE
            if (acceptable) {
                assertEquals("step $step: $rate", rate, sane)
            } else {
                assertEquals("step $step: $rate", null, sane)
            }
        }
    }

    @Test
    fun theCallShapeFollowsTheApiLevel() {
        for (sdk in 21..40) {
            val canVote = FrameRateVote.canVote(sdk)
            assertEquals("sdk $sdk", sdk >= 30, canVote)
            // The three-argument call is only ever used where a vote exists.
            assertTrue("sdk $sdk", sdk < FrameRateVote.STRATEGY_SDK || canVote)
        }
    }
}
