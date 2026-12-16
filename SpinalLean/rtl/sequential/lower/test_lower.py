"""Fault injection at the byte and Yosys boundaries. No proof artifacts are inputs."""

from copy import deepcopy
import unittest

from lower import HERE, Reject, lower, source


class CounterTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rtl = (HERE / "Counter.v").read_bytes()
        cls.original = source(cls.rtl)

    def setUp(self):
        self.module = deepcopy(self.original)

    def cell(self, kind):
        return next(c for c in self.module["cells"].values() if c["type"] == kind)

    def reject(self, code):
        with self.assertRaises(Reject) as e:
            lower(self.module)
        self.assertEqual(e.exception.code, code)

    def test_regenerate(self):
        self.assertEqual(lower(self.module), (HERE / "CounterRtl.lean").read_bytes())

    def test_unapproved_source(self):
        for change, code in [(b"// changed", "source.hash"), (b"initial count = 0;", "source.init"),
                             (b"assign last = 1'bx;", "source.unknown-bit")]:
            with self.subTest(code=code), self.assertRaises(Reject) as e:
                source(self.rtl.replace(b"endmodule", change + b"\nendmodule"))
            self.assertEqual(e.exception.code, code)

    def test_swapped_count_bits(self):
        self.module["ports"]["count"]["bits"].reverse()
        self.reject("ports")

    def test_power_on_value(self):
        self.module["netnames"]["count"]["attributes"]["init"] = "0000"
        self.reject("net.init")

    def test_x_on_d(self):
        self.cell("$dff")["connections"]["D"][0] = "x"
        self.reject("net.unknown-bit")

    def test_z_on_net(self):
        self.module["netnames"]["count"]["bits"][0] = "z"
        self.reject("net.unknown-bit")

    def test_unknown_cell(self):
        self.cell("$add")["type"] = "$unrecognized"
        self.reject("cell.type")

    def test_falling_edge(self):
        self.cell("$dff")["parameters"]["CLK_POLARITY"] = "0"
        self.reject("dff.shape")

    def swap_arms(self, port):
        select = self.module["ports"][port]["bits"]
        pins, = [c["connections"] for c in self.module["cells"].values()
                 if c["type"] == "$mux" and c["connections"]["S"] == select]
        pins["A"], pins["B"] = pins["B"], pins["A"]

    def test_inverted_enable(self):
        self.swap_arms("up")
        self.reject("mux.enable")

    def test_inverted_reset(self):
        self.swap_arms("reset")
        self.reject("mux.reset")

    def test_different_limit(self):
        self.cell("$eq")["connections"]["B"] = ["0", "0", "0", "1"]
        self.reject("net.hash")
