package spinallean

import spinal.core._
import spinal.core.internals._

/** Test designs. Together they use every construct in [[Support.constructs]]. */
object Designs {
  class BoolOps extends Component {
    val a, b, c = in Bool()
    val o = out Bits (9 bits)
    o := (a && b) ## (a || b) ## (a ^ b) ## (!a) ## (a === b) ## (a =/= b) ## Mux(c, a, b) ## True ## (False || c)
    val r = out Bits (3 bits)
    r := a #* 3
  }

  class UIntOps(w: Int) extends Component {
    val a, b = in UInt (w bits)
    val c = in Bool()
    val add, sub, and, or, xor, not, mux, shl, shr, rotated = out UInt (w bits)
    val mul = out UInt (2 * w bits)
    val grow = out UInt (w + 1 bits)
    val cmp = out Bits (6 bits)
    val nested = out UInt (w + 2 bits)
    add := a + b; sub := a - b; and := a & b; or := a | b; xor := a ^ b; not := ~a
    mux := Mux(c, a, b)
    mul := a * b
    grow := a +^ b
    cmp := (a < b) ## (a <= b) ## (a > b) ## (a >= b) ## (a === b) ## (a =/= b)
    shl := a |<< b(1 downto 0); shr := a >> b(1 downto 0)
    rotated := (a |<< 1) | (a |>> (w - 1))
    nested := ((a + b).resize(w + 2) + (a - b).resize(w + 2)) ^ U(5, w + 2 bits)
  }

  class SIntOps(w: Int) extends Component {
    val a, b = in SInt (w bits)
    val s = in UInt (2 bits)
    val c = in Bool()
    val add, sub, and, or, xor, not, neg, mux, asr, shl, asrFixed, shlFixed = out SInt (w bits)
    val mul = out SInt (2 * w bits)
    val wide = out SInt (w + 3 bits)
    val shlWide = out SInt (w + 3 bits)
    val cmp = out Bits (6 bits)
    val mixed = out Bits (w bits)
    add := a + b; sub := a - b; and := a & b; or := a | b; xor := a ^ b; not := ~a; neg := -a
    mux := Mux(c, a, S(-3, w bits))
    mul := a * b
    wide := a.resize(w + 3) + b.resize(w + 3)
    shlWide := a << s
    cmp := (a < b) ## (a <= b) ## (a > b) ## (a >= b) ## (a === b) ## (a =/= b)
    asr := a >> s; shl := a |<< s; asrFixed := a |>> 2; shlFixed := a |<< 2
    mixed := (a |>> 1).asBits & (b >> s).asBits // an arithmetic shift inside an unsigned expression
  }

  class BitsOps(w: Int) extends Component {
    val a, b = in Bits (w bits)
    val s = in UInt (2 bits)
    val c = in Bool()
    val and, or, xor, not, mux, shr, shl, shrFixed, shlFixed = out Bits (w bits)
    val cat = out Bits (2 * w bits)
    val rep = out Bits (3 * w bits)
    val grow = out Bits (w + 2 bits)
    val growBy = out Bits (w + 3 bits)
    val shrink = out Bits (w - 1 bits)
    val red = out Bits (5 bits)
    and := a & b; or := a | b; xor := a ^ b; not := ~a; mux := Mux(c, a, b)
    shr := a >> s; shl := a |<< s; shrFixed := a |>> 1; shlFixed := a |<< 1
    cat := a ## b; rep := a #* 3; grow := a << 2; growBy := a << s; shrink := a >> 1
    red := a.orR ## a.andR ## a.xorR ## (a === b) ## (a =/= b)
  }

  /** Casts, resizes, typed repeats and shifts, slices and indexed reads. */
  class Slices extends Component {
    val a = in Bits (8 bits)
    val i = in UInt (3 bits)
    val j = in UInt (2 bits)
    val u = a.asUInt
    val n = a.asSInt
    val bit = out Bits (6 bits)
    bit := a(5) ## u(6) ## n(7) ## a(i) ## u(i) ## n(i)
    val slice = out Bits (9 bits)
    slice := a(6 downto 4) ## u(3 downto 1) ## n(7 downto 5)
    val part = out Bits (12 bits)
    part := a(j, 4 bits) ## u(j, 4 bits) ## n(j, 4 bits)
    val trunc = out Bits (9 bits)
    trunc := a.resize(3) ## u.resize(3) ## n.resize(3)
    val ext = out Bits (36 bits)
    ext := a.resize(12) ## u.resize(12) ## n.resize(12)
    val casts = out Bits (26 bits)
    casts := u.asSInt.asBits ## n.asUInt.asBits ## a(0).asBits ## (u #* 1) ## a(1).asBits
    val shifts = out Bits (47 bits)
    shifts := (u >> 3) ## (n >> 3) ## (u << 2) ## (n << 2) ## (u |<< 3) ## (n.resize(9))
    val lost = out Bits (27 bits)
    lost := (u << j) ## (n #* 2)
    val typed = out Bits (32 bits)
    typed := (u @* 2) ## (n @* 2)
    val inner = out Bits (4 bits)
    inner := ((a ## a) >> 3)(6 downto 3)
  }

  /** Literal operands in every position. Lean needs parentheses around a literal before `.method`. */
  class Literals extends Component {
    val a = in UInt (5 bits)
    val i = in UInt (3 bits)
    val shifted = out Bits (24 bits)
    shifted := (B(0x96, 8 bits) >> i) ## (S(-100, 8 bits) >> i) ## (U(1, 8 bits) |<< i)
    val table = out Bits (3 bits)
    table := B(0x96, 8 bits)(i) ## U(0x35, 8 bits)(i) ## S(-77, 8 bits)(i)
    val resized = out Bits (18 bits)
    resized := S(-5, 4 bits).resize(12) ## S(-77, 8 bits).resize(6)
    val compare = out Bits (4 bits)
    compare := (U(7, 5 bits) < a) ## (S(-3, 5 bits) <= a.asSInt) ## (U(9, 5 bits) === a) ## (U(6, 5 bits) >= a)
    val product = out SInt (10 bits)
    product := S(-7, 5 bits) * a.asSInt
    val window = out UInt (9 bits)
    window := 0
    window(i, 2 bits) := 2
  }

  class Muxes extends Component {
    val sel = in UInt (2 bits)
    val x = in Bits (12 bits)
    val b = out Bits (3 bits)
    val u = out UInt (3 bits)
    val s = out SInt (3 bits)
    val l = out Bool()
    val three = out Bits (4 bits)
    val bi = out Bits (8 bits)
    b := x.subdivideIn(3 bits)(sel)
    u := Vec(x.subdivideIn(3 bits).map(_.asUInt))(sel)
    s := Vec(x.subdivideIn(3 bits).map(_.asSInt))(sel)
    val flags = x(3 downto 0).asBools; l := flags(sel)
    val nibbles = x.subdivideIn(4 bits); three := nibbles(sel) // three inputs, two select bits
    bi := Mux(sel(0), x(3 downto 0), x(7 downto 4)) ## Mux(sel(0), x(3 downto 2).asSInt, S(-1, 2 bits)) ## Mux(sel(1), x(1 downto 0).asUInt, U(2, 2 bits))
  }

  /** Later assignments win, partial assignments keep the other bits. */
  class Conditional extends Component {
    val op = in Bits (3 bits)
    val a, b = in UInt (4 bits)
    val i = in UInt (2 bits)
    val last = out UInt (4 bits)
    last := a
    when(op(0)) { last := b; when(op(1)) { last(2 downto 1) := a(1 downto 0) } } elsewhen (op(2)) { last(3) := False }
    val split = out UInt (4 bits)
    when(op(0)) { split(3 downto 2) := a(1 downto 0); split(1 downto 0) := b(3 downto 2) } otherwise { split := ~b }
    val pieces = out Bits (4 bits)
    pieces(0) := a(0); pieces(3 downto 1) := b(2 downto 0).asBits
    when(op === 5) { pieces(2) := a(3) }
    val table = out UInt (4 bits)
    switch(op) {
      is(0) { table := a + b }
      is(1, 2) { table := a - b }
      is(3) { table := a; when(a === b) { table := 0 } }
      default { table := b }
    }
    val complete = out Bits (2 bits)
    switch(i) { is(0) { complete := 1 }; is(1) { complete := 3 }; is(2) { complete := 0 }; is(3) { complete := 2 } }
    val hold = out UInt (4 bits)
    hold := 9
    switch(op) { is(6) { hold := a }; is(7) { hold(1 downto 0) := b(1 downto 0) } }
    val masked = out Bits (2 bits)
    switch(op) { is(M"1--") { masked := 1 }; is(M"-1-") { masked := 2 }; default { masked := 3 } }
    val dynamicKey = out Bits (2 bits)
    switch(a) { is(b) { dynamicKey := 1 }; is(b + 1) { dynamicKey := 2 }; default { dynamicKey := 0 } }
    val onBool = out Bits (2 bits)
    switch(op(1)) { is(True) { onBool := 1 }; is(False) { onBool := 2 } }
    val indexed = out Bits (4 bits)
    indexed := b.asBits
    when(op(1)) { indexed(i) := op(0) }
    val window = out UInt (5 bits)
    window := a.resized
    window(i, 2 bits) := b(1 downto 0)
    val early = out Bits (2 bits)
    early.allowOverride()
    when(op(0)) { early := 3 }
    early := op(2 downto 1)
  }

  class Leaf(w: Int, invert: Boolean) extends Component {
    val io = new Bundle { val x = in UInt (w bits); val y = out UInt (w bits); val zero = out Bool() }
    io.y := (if (invert) ~io.x else io.x) + 1
    io.zero := io.y === 0 // reads its own output
  }

  class Middle(w: Int) extends Component {
    val io = new Bundle { val x = in UInt (w bits); val y = out UInt (w bits) }
    val first, second = new Leaf(w, false)
    first.io.x := io.x
    second.io.x := first.io.y
    when(first.io.zero) { second.io.x := 3 }
    io.y := second.io.y
  }

  class Hierarchy extends Component {
    val io = new Bundle { val x = in UInt (6 bits); val y, z = out UInt (6 bits) }
    val middle = new Middle(6)
    val other = new Leaf(6, true)
    middle.io.x := io.x
    other.io.x := middle.io.y
    io.y := other.io.y
    io.z := other.io.y ^ middle.io.y
  }

  /** Names that would change or break the Lean text if they were copied. */
  class Names extends Component {
    val a = in Bits (4 bits)
    val q = out Bits (4 bits)
    val t = Bits(4 bits).setName("true")
    val l = Bits(4 bits).setName("theorem")
    val v = Bits(4 bits).setName("v")
    val u1 = Bits(4 bits).setName("_under")
    val u2 = Bits(4 bits).setName("under")
    val d = Bits(4 bits).setName("a$b")
    t := ~a; l := t ^ 1; v := l; v(0) := a(3); u1 := v |<< 1; u2 := u1 ^ a; d := u2 & t
    q := d | B(2, 4 bits)
  }

  /** A signal read many times at each level. Copying expressions instead of naming them grows as 3^40. */
  class Sharing extends Component {
    val a = in UInt (8 bits)
    val q = out UInt (8 bits)
    var x = a
    for (n <- 0 until 40) { val y = UInt(8 bits).setName(s"x$n"); y := (x ^ (x |<< 1)) + x; x = y }
    q := x
  }

  /** The operation shapes of an RV64 integer ALU: add/sub, word results, signed and unsigned
    * compare, 65-bit arithmetic right shift, bit reversal, and priority and population counts. */
  class AluShapes extends Component {
    val fn = in UInt (5 bits)
    val dw = in UInt (1 bits)
    val in1, in2 = in UInt (64 bits)
    val o = out UInt (64 bits)
    val less = out Bool()
    val isSub = fn(3)
    val in2Inv = Mux(isSub, ~in2, in2)
    val sum = in1 + in2Inv + U(isSub).resize(64)
    val slt = Mux(in1(63) === in2(63), sum(63), Mux(fn(1), in2(63), in1(63)))
    less := fn(0) ^ Mux(!fn(3), (in1 ^ in2Inv) === 0, slt)
    val shamt = ((in2(5) & (dw === 1)) ## in2(4 downto 0)).asUInt
    val right = (Mux(dw === 1, in1(63 downto 32).asBits, (isSub && in1(31)) #* 32) ## in1(31 downto 0)).asUInt
    val shin = Mux(fn === 5 || fn === 11, right, right.reversed)
    val shifted = (((isSub & shin(63)) ## shin).asSInt >> shamt).asBits(63 downto 0).asUInt
    val lowest = in1 & ~(in1 - 1)
    val count = in1.asBools.map(b => U(b).resize(7)).reduce(_ + _)
    val result = UInt(64 bits)
    switch(fn) {
      is(0, 10) { result := sum }
      is(1) { result := shifted.reversed }
      is(5, 11) { result := shifted }
      is(16) { result := count.resize(64) }
      is(17) { result := lowest }
      default { result := U(slt).resize(64) | (in1 ^ in2Inv) }
    }
    o := result
    def high(sign: Bool): Bits = sign #* 32
    when(dw === 0) { o := (high(result(31)) ## result(31 downto 0)).asUInt }
  }
}
