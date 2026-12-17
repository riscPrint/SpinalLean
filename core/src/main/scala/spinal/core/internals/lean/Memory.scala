package spinal.core.internals.lean

import spinal.core.{Mem, randomBoot}

/** The exact shape of one memory. The depth is the declared word count, never a power of two above it.
  * An address can therefore have values that select no word. This type gives them no meaning. */
private[lean] final case class MemoryDescriptor(depth: Int, width: Int) {
  require(depth > 0, s"a memory needs at least one word, got $depth")
  require(width > 0, s"a memory word needs at least one bit, got $width")

  /** The state type. Each value is one possible contents. `_root_` avoids capture by an RTL name. */
  def lean: String = s"_root_.Vector (BitVec $width) $depth"
}

private[lean] object MemoryDescriptor {
  /** Reads the shape from the checked graph, where SpinalHDL has already removed zero-width memories.
    * Power-on contents would be lost here, so it refuses them. `randBoot` records them only as a tag,
    * and the Verilog emitter writes them as an initial block. */
  def of(mem: Mem[_], provenance: Provenance): MemoryDescriptor = {
    def reject(construct: String, detail: String): Nothing =
      throw new UnsupportedDesignException(List(Unsupported(construct, Clocking.pathOf(mem.getComponent()),
        s"memory ${mem.getName()}: $detail", provenance.of(mem))))

    if (mem.wordCount <= 0) reject("empty memory", "it has no words")
    if (mem.initialContent != null) reject("memory initial contents", "the descriptor holds only the shape")
    if (mem.hasTag(randomBoot)) reject("power-on value", "an initial block in the RTL sets every word to all ones")
    MemoryDescriptor(mem.wordCount, mem.width)
  }
}

/** One supplied contents with exactly one word per address. Word 0 comes first. */
private[lean] final case class MemoryContents(memory: MemoryDescriptor, words: Vector[BigInt]) {
  require(words.size == memory.depth, s"expected ${memory.depth} words, got ${words.size}")
  for ((word, address) <- words.zipWithIndex)
    require(word.signum >= 0 && word.bitLength <= memory.width, s"word $address does not fit in ${memory.width} bits: $word")

  def apply(address: BigInt): BigInt = {
    require(address >= 0 && address < memory.depth, s"address $address is outside a memory of ${memory.depth} words")
    words(address.toInt)
  }

  /** A closed Lean term of type `memory.lean`. */
  def lean: String =
    words.map(w => s"0x${w.toString(16)}#${memory.width}").mkString("(#v[", ", ", s"] : ${memory.lean})")
}
