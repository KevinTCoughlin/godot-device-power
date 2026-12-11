// SPDX-FileCopyrightText: 2026 Kevin Coughlin
//
// SPDX-License-Identifier: MIT

pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        // org.godotengine:godot comes from Google's Maven Central mirror (the
        // same artifacts). GitHub-hosted runners are often answered HTTP 429
        // by repo1.maven.org, and Gradle fails rather than trying the next
        // repository; check_godot_lib.sh falls back to this host for the
        // same reason.
        exclusiveContent {
            forRepository {
                maven("https://maven-central.storage-download.googleapis.com/maven2/") {
                    name = "MavenCentralGoogleMirror"
                }
            }
            filter { includeGroup("org.godotengine") }
        }
        mavenCentral()
    }
}

rootProject.name = "godot-device-power"
include(":plugin")
