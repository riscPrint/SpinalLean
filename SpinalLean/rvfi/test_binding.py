import json
import unittest
from pathlib import Path
from check import check, unique

HERE = Path(__file__).parent


class BindingTest(unittest.TestCase):
    def setUp(self):
        self.binding, self.manifest = [
            json.loads((HERE / name).read_text(), object_pairs_hook=unique)
            for name in ("example.json", "example.manifest.json")]

    def test_explicit(self):
        check(self.binding, self.manifest, "Demo", 1)
        for top, lanes in [("Other", 1), ("Demo", 2), ("Demo", 0)]:
            with self.assertRaises(ValueError):
                check(self.binding, self.manifest, top, lanes)

    def test_no_discovery(self):
        channel = self.binding["channels"][0]
        for name in ("io_valid", "no_such_port", 0, None):
            channel["order"] = name
            with self.assertRaises(ValueError):
                check(self.binding, self.manifest, "Demo", 1)
        del channel["order"]
        with self.assertRaises(ValueError):
            check(self.binding, self.manifest, "Demo", 1)

    def test_wrong_port(self):
        for change in [{"width": 2}, {"width": True}, {"direction": "in"}]:
            self.manifest["ports"][0] = dict(rtl="io_valid", width=1, direction="out") | change
            with self.assertRaises(ValueError):
                check(self.binding, self.manifest, "Demo", 1)

    def test_two_channels(self):
        other = {key: value + "_1" for key, value in self.binding["channels"][0].items()}
        self.binding["channels"].append(other)
        self.manifest["ports"] += [dict(p, rtl=p["rtl"] + "_1") for p in self.manifest["ports"]]
        check(self.binding, self.manifest, "Demo", 2)
        self.binding["channels"][1]["valid"] = "io_valid"
        with self.assertRaises(ValueError):
            check(self.binding, self.manifest, "Demo", 2)

    def test_duplicates(self):
        with self.assertRaises(ValueError):
            json.loads('{"valid":"a","valid":"b"}', object_pairs_hook=unique)
        self.binding["channels"] *= 2
        with self.assertRaises(ValueError):
            check(self.binding, self.manifest, "Demo", 2)
