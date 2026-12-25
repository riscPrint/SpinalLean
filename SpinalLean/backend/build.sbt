ThisBuild / scalaVersion := "2.13.14"
ThisBuild / organization := "spinallean"
ThisBuild / version := "0.1.0-SNAPSHOT"

val emitter = "core/src/main/scala/spinal/core/internals/lean"

lazy val spinallean = {
  SpinalAxis.source.foreach { root =>
    if (!(root / emitter / "SpinalLean.scala").isFile)
      sys.error(s"RVW_SPINAL_SOURCE=$root lacks the relocated Lean emitter in $emitter. " +
        "Use a checkout with the emitter or unset RVW_SPINAL_SOURCE for SpinalHDL 1.15.0.")
  }

  Project("spinallean", file("."))
    .dependsOn(SpinalAxis.projects("core"): _*)
    .settings(SpinalAxis.settings("core"))
    .settings(
      name := "spinallean",
      Compile / unmanagedSourceDirectories ++= {
        if (SpinalAxis.source.isDefined) Nil
        else Seq(baseDirectory.value.getParentFile.getParentFile / emitter)
      },
      // Only these entry point specs require members absent from the release jars.
      Test / unmanagedSources ~= { files =>
        if (SpinalAxis.source.isDefined) files
        else files.filterNot(f => Set("N5Spec.scala", "N6Spec.scala")(f.getName))
      },
      libraryDependencies ++= Seq(
        "com.lihaoyi" %% "ujson" % "3.3.1" % Test,
        "org.scalatest" %% "scalatest" % "3.2.19" % Test
      ),
      scalacOptions ++= Seq("-deprecation", "-feature", "-language:reflectiveCalls"),
      Test / fork := true,
      Test / javaOptions += "-Xss64m",
      Test / parallelExecution := !sys.env.get("SBT_TEST_PARALLEL").exists(v => v == "0" || v.equalsIgnoreCase("false")),
      Test / testForkedParallel := !sys.env.get("SBT_TEST_PARALLEL").exists(v => v == "0" || v.equalsIgnoreCase("false")),
      Test / testOptions ++= {
        if (sys.env.get("SBT_TEST_PARALLEL").exists(v => v == "0" || v.equalsIgnoreCase("false"))) Nil
        else Seq(Tests.Argument(TestFrameworks.ScalaTest, s"-P${math.max(2, java.lang.Runtime.getRuntime.availableProcessors())}"))
      }
    )
}
