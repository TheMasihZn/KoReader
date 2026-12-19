// IntelliJ plugin: shows UniOS's threads of thought in IntelliJ's own Git log.
// Not built yet (needs the IntelliJ Platform Gradle plugin and an IDE download).
plugins {
    id("org.jetbrains.kotlin.jvm") version "2.1.0"
    id("org.jetbrains.intellij.platform") version "2.2.1"
}
group = "io.github.themasihzn"
version = "0.1.0"
repositories {
    mavenCentral()
    intellijPlatform { defaultRepositories() }
}
dependencies {
    intellijPlatform {
        intellijIdeaCommunity("2024.3")
        bundledPlugin("Git4Idea")
    }
}
