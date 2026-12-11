// SPDX-FileCopyrightText: 2026 Kevin Coughlin
//
// SPDX-License-Identifier: MIT

// Godot 4.7.2's export dexes this AAR with AGP 8.6.1 and Kotlin 2.1.21
// (platform/android/java/app/config.gradle, Gradle 8.11.1). Kotlin stays on
// 2.1.21, the last 2.1 release: Kotlin 2.2 class files need R8 8.10.21, and
// that export's R8 is 8.6.x. AGP 9 rejects any Kotlin Gradle plugin older
// than 2.2.10, so Gradle 9.9.3 and AGP 9 are not usable while 4.7.2 exports are
// supported.
//
// AGP 8.13.2 is the newest 8.x release. Godot 4.8's template builds with it
// and this same Kotlin, and it is the first 8.x line that officially compiles
// API 36. It needs Gradle 8.13 or newer. This build uses Gradle 8.14.9;
// Gradle 9 is the AGP 9 line. The release pin is
// org.godotengine:godot:4.8.0.stable; scripts/check_godot_lib.sh still
// compiles these sources against 4.7.2.stable.
plugins {
    id("com.android.library") version "8.13.2" apply false
    id("org.jetbrains.kotlin.android") version "2.1.21" apply false
}
