package spinallean

import java.io.File
import java.lang.reflect.Modifier
import java.nio.file.Files
import java.util.jar.JarFile
import org.scalatest.funsuite.AnyFunSuite
import spinal.core.internals.{Expression, Statement}
import scala.jdk.CollectionConverters._

/** Compare the reviewed inventory to the compiled core on this build axis.
  * Enumerate classes without instantiating nodes or running their static initializers. */
class InventorySpec extends AnyFunSuite {
  test("every concrete core Expression and Statement has a reviewed disposition") {
    val anchor = classOf[Expression]
    val file = new File(anchor.getProtectionDomain.getCodeSource.getLocation.toURI)
    val entries = if (file.isDirectory) {
      val root = file.toPath
      val paths = Files.walk(root.resolve("spinal/core"))
      try paths.iterator.asScala.map(p => root.relativize(p).toString.replace(File.separatorChar, '/')).toList
      finally paths.close()
    } else {
      val jar = new JarFile(file)
      try jar.entries.asScala.map(_.getName).toList
      finally jar.close()
    }
    val actual = entries.filter(n => n.startsWith("spinal/core/") && n.endsWith(".class")).flatMap { path =>
      val cls = Class.forName(path.stripSuffix(".class").replace('/', '.'), false, anchor.getClassLoader)
      val kind = (if (anchor.isAssignableFrom(cls)) "E" else "") +
        (if (classOf[Statement].isAssignableFrom(cls)) "S" else "")
      if (kind.isEmpty || Modifier.isAbstract(cls.getModifiers)) None
      else Some(s"$kind\t${cls.getName}\t${if (Support.constructs(Support.idOf(cls))) "listed" else "other"}")
    }.toSet
    assert(actual.nonEmpty)
    val expected = Files.readAllLines(new File("inventory.tsv").toPath).asScala.drop(1).map(
      _.split("\t").take(3).mkString("\t")).toSet
    assert(actual == expected, "\nUnreviewed:\n" + (actual -- expected).toList.sorted.mkString("\n") +
      "\nRemoved:\n" + (expected -- actual).toList.sorted.mkString("\n"))
  }
}
