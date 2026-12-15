ThisBuild / scalaVersion := "2.13.14"
ThisBuild / organization := "spinallean"
ThisBuild / version := "0.1.0-SNAPSHOT"

lazy val spinallean = (project in file("."))
  .dependsOn(SpinalAxis.projects("core"): _*)
  .settings(SpinalAxis.settings("core"))
  .settings(
    name := "spinallean",
    libraryDependencies ++= Seq(
      "com.lihaoyi" %% "ujson" % "3.3.1",
      "org.scalatest" %% "scalatest" % "3.2.19" % Test
    ),
    scalacOptions ++= Seq("-deprecation", "-feature", "-language:reflectiveCalls"),
    Test / fork := true,
    Test / javaOptions += "-Xss64m",
    Test / parallelExecution := false
  )
