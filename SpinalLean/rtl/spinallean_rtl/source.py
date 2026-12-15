"""Reject Verilog text whose meaning Yosys can change before it writes the netlist.

Yosys follows synthesis rules. It defines `SYNTHESIS`, obeys `full_case` comments, ignores
sensitivity lists and delays, and may fold an unknown bit to a constant. The netlist shows none of
this. The scan therefore accepts only the small subset that SpinalHDL emits for combinational logic.
It does not parse Verilog. Yosys still decides the structure.
"""

from __future__ import annotations

import re

from .errors import unsupported

ALLOWED_KEYWORDS = set(
    "always assign begin case default else end endcase endmodule if input localparam module output "
    "reg signed wire".split()
)

# IEEE 1364-2005, Annex B.
KEYWORDS = set(
    "always and assign automatic begin buf bufif0 bufif1 case casex casez cell cmos config deassign "
    "default defparam design disable edge else end endcase endconfig endfunction endgenerate endmodule "
    "endprimitive endspecify endtable endtask event for force forever fork function generate genvar "
    "highz0 highz1 if ifnone incdir include initial inout input instance integer join large liblist "
    "library localparam macromodule medium module nand negedge nmos nor noshowcancelled not notif0 "
    "notif1 or output parameter pmos posedge primitive pull0 pull1 pulldown pullup "
    "pulsestyle_onevent pulsestyle_ondetect rcmos real realtime reg release repeat rnmos rpmos rtran "
    "rtranif0 rtranif1 scalared showcancelled signed small specify specparam strong0 strong1 supply0 "
    "supply1 table task time tran tranif0 tranif1 tri tri0 tri1 triand trior trireg unsigned use uwire "
    "vectored wait wand weak0 weak1 while wire wor xnor xor".split()
)

PRAGMA = re.compile(r"\b(synopsys|synthesis|pragma|translate_o(?:n|ff)|full_case|parallel_case)\b", re.I)

TOKEN = re.compile(
    r"""(?P<comment>//[^\n]*|/\*.*?\*/)
      | (?P<string>")
      | (?P<directive>`\w*)
      | (?P<escaped>\\\S*)
      | (?P<system>\$\w+)
      | (?P<star>@\s*(?:\*|\(\s*\*\s*\)))
      | (?P<event>@)
      | (?P<attribute>\(\*)
      | (?P<based>'\s*[sS]?\s*[bodhBODH]\s*[0-9a-fA-FxXzZ?_]+)
      | (?P<hash>\#)
      | (?P<word>[A-Za-z_]\w*)
      | (?P<number>\d[\d_]*)
      | (?P<space>\s+)
      | (?P<other>.)""",
    re.X | re.S,
)


def check_source(text: str, name: str = "rtl.v") -> None:
    """Raise `Reject` at the first construct outside the accepted subset."""
    line = 1
    after_always = False
    for m in TOKEN.finditer(text):
        kind, tok = m.lastgroup, m.group()
        where = f"{name}:{line}"
        line += tok.count("\n")
        if kind == "space":
            continue
        if kind == "comment":
            if PRAGMA.search(tok):
                raise unsupported("source.pragma", f"synthesis pragma in a comment: {tok.strip()}", where)
            continue
        if after_always and kind != "star":
            raise unsupported("source.sensitivity", "only `always @(*)` is accepted", where)
        follows_always, after_always = after_always, False
        if kind == "string":
            raise unsupported("source.string", "string literal", where)
        if kind == "directive":
            end = text.find("\n", m.start())
            rest = text[m.start() : end if end >= 0 else len(text)]
            if not re.fullmatch(r"`timescale\s+\w+\s*/\s*\w+\s*", rest):
                raise unsupported("source.directive", f"compiler directive {tok}", where)
        elif kind == "escaped":
            raise unsupported("source.escaped-name", f"escaped identifier {tok}", where)
        elif kind == "system" and tok not in ("$signed", "$unsigned"):
            raise unsupported("source.system-task", f"system task or function {tok}", where)
        elif kind in ("star", "event") and not follows_always:
            raise unsupported("source.event", "event control outside `always @(*)`", where)
        elif kind == "attribute":
            raise unsupported("source.attribute", "Verilog attribute", where)
        elif kind == "based" and re.search(r"[xXzZ?]", tok.lstrip("'")):
            raise unsupported("source.unknown-bit", f"unknown or wildcard bit in {tok}", where)
        elif kind == "hash":
            raise unsupported("source.hash", "delay or parameter override", where)
        elif kind == "word" and tok in KEYWORDS:
            if tok not in ALLOWED_KEYWORDS:
                raise unsupported("source.keyword", f"keyword `{tok}`", where)
            after_always = tok == "always"

