package spinallean

import spinal.core._

import scala.util.Random

/** A seeded combinational design. Node `k` depends only on inputs and earlier nodes and drives
  * output `o<k>`. `keep` drops outputs without changing the other nodes, which reduces a failure.
  * With `registers`, nodes also read registers, and later nodes drive those registers. */
class RandomDesign(seed: Long, size: Int, keep: Int => Boolean = _ => true, registers: Int = 0) extends Component {
  private val rnd = new Random(seed)
  private def widthOf() = Seq(1, 2, 3, 5, 8, 16, 31, 32, 33, 63, 64, 65, 70)(rnd.nextInt(13))
  private def pick[T](xs: Seq[T]): T = xs(rnd.nextInt(xs.size))

  private var flags = Seq.tabulate(2)(n => in(Bool()).setName(s"c$n"))
  private var values = Seq.tabulate(4)(n => in(Bits(widthOf() bits)).setName(s"a$n"))

  private val state = Seq.tabulate(registers)(n => Reg(Bits(widthOf() bits)).setName(s"r$n"))
  values ++= state

  private def bits(w: Int): Bits = pick(values).resize(w)
  private def u(w: Int): UInt = bits(w).asUInt
  private def s(w: Int): SInt = if (rnd.nextBoolean()) bits(w).asSInt else pick(values).asSInt.resize(w)
  private def flag(): Bool = pick(flags)
  private def small(): UInt = u(1 + rnd.nextInt(3))

  private def vector(w: Int): Bits = rnd.nextInt(22) match {
    case 0  => (u(w) + u(w)).asBits
    case 1  => (u(w) - u(w)).asBits
    case 2  => (s(w) + s(w)).asBits
    case 3  => (-s(w)).asBits
    case 4  => (u((w + 1) / 2) * u((w + 1) / 2)).asBits.resize(w)
    case 5  => (s((w + 1) / 2) * s((w + 1) / 2)).resize(w).asBits
    case 6  => (bits(w) & ~bits(w)) ^ (bits(w) | bits(w))
    case 7  => (s(w) >> small()).asBits
    case 8  => (u(w) >> small()).asBits
    case 9  => (bits(w) |<< small())
    case 10 => (s(w) << small()).resize(w).asBits
    case 11 => (bits(w) << small()).resize(w)
    case 12 => (s(w) |>> rnd.nextInt(w)).asBits
    case 13 => ((s(w) |>> rnd.nextInt(w)).asBits & (u(w) + 1).asBits)
    case 14 => Mux(flag(), bits(w), bits(w))
    case 15 => Mux(flag(), s(w), s(w)).asBits
    case 16 => (pick(values) ## pick(values) ## flag()).resize(w)
    case 17 => (flag() #* w)
    case 18 => Vec(bits(w), bits(w), bits(w), bits(w))(u(2))
    case 19 => (pick(values).asSInt.resize(w + 5) + s(w + 5)).asBits(w + 4 downto 5)
    case 20 => bits(w) ^ B(BigInt(w, rnd), w bits)
    case _  => conditional(w)
  }

  private def conditional(w: Int): Bits = {
    val r = Bits(w bits)
    r := bits(w)
    when(flag()) {
      val lo = rnd.nextInt(w)
      val hi = lo + rnd.nextInt(w - lo)
      r(hi downto lo) := bits(hi - lo + 1)
      when(flag()) { r(rnd.nextInt(w)) := flag() } otherwise { r := bits(w) }
    } elsewhen (flag()) { r := ~bits(w) }
    switch(u(2)) { is(0) { r := bits(w) }; is(1, 3) { r(0) := flag() } }
    r
  }

  private def condition(): Bool = {
    val w = widthOf()
    rnd.nextInt(10) match {
      case 0 => u(w) < u(w)
      case 1 => s(w) < s(w)
      case 2 => s(w) <= s(w)
      case 3 => u(w) === u(w)
      case 4 => bits(w).xorR
      case 5 => bits(w).orR && !bits(w).andR
      case 6 => bits(w)(rnd.nextInt(w))
      case 7 => bits(8)(u(3))
      case 8 => flag() ^ (flag() || flag())
      case _ => (u(w) + u(w)) >= u(w)
    }
  }

  for (k <- 0 until size) {
    if (rnd.nextInt(4) == 0) {
      val n = Bool().setName(s"n$k")
      n := condition()
      flags :+= n
      if (keep(k)) out(Bool()).setName(s"o$k") := n
    } else {
      val w = widthOf()
      val n = Bits(w bits).setName(s"n$k")
      n := vector(w)
      values :+= n
      if (keep(k)) out(Bits(w bits)).setName(s"o$k") := n
    }
  }

  for (r <- state) {
    val w = r.getWidth
    if (rnd.nextInt(3) > 0) r.init(BigInt(w, rnd))
    rnd.nextInt(3) match {
      case 0 => r := vector(w)
      case 1 => when(flag()) { r := vector(w) } elsewhen (flag()) { r(rnd.nextInt(w)) := flag() }
      case _ =>
        r := pick(state).resize(w) // often an exchange or a shift between registers
        switch(u(2)) { is(0) { r := r }; is(2) { r(w - 1 downto w / 2) := bits(w - w / 2) } }
    }
  }
}
