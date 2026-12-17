// Compiles the pinned BOOM archive, the v1 facade and the emitter against released SpinalHDL.
// ../run.sh copies this build to a disposable directory and sets both variables.
def dir(name: String) = file(sys.env.getOrElse(name, sys.error(s"set $name")))

lazy val survey = (project in file(".")).settings(
  scalaVersion := "2.13.14",
  libraryDependencies ++= Seq(
    "com.github.spinalhdl" %% "spinalhdl-core" % "1.15.0",
    "com.github.spinalhdl" %% "spinalhdl-lib" % "1.15.0",
    compilerPlugin("com.github.spinalhdl" %% "spinalhdl-idsl-plugin" % "1.15.0")),
  Compile / unmanagedSourceDirectories ++= Seq(
    dir("BO1_BOOM") / "src/main/scala",
    dir("BO1_FORK") / "SpinalLean/backend/src/main/scala",
    dir("BO1_FORK") / "core/src/main/scala/spinal/core/internals/lean"),
  scalacOptions ++= Seq("-deprecation", "-feature", "-language:reflectiveCalls"),
  run / fork := true,
  run / javaOptions ++= Seq("-Xmx12g", "-Xss512m"))
