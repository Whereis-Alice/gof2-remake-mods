"""Offline formula, manifest and Lua checks; never launches the game."""
from __future__ import annotations

import json
import pathlib
import sys
import argparse


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dependency-dir", type=pathlib.Path)
    args = parser.parse_args()
    if args.dependency_dir:
        sys.path.insert(0, str(args.dependency_dir.resolve()))
    from lupa.lua52 import LuaRuntime

    root = pathlib.Path(__file__).resolve().parents[1]
    manifest = json.loads((root / "mod.json").read_text(encoding="utf-8-sig"))
    assert manifest["id"] == "gof2_collision_damage_display"
    assert manifest["name"] == "GoF2 Re 撞击伤害计算显示"
    assert manifest["version"] == "1.0.2"
    assert "gof2_collision_damage>=1.2.3" in manifest["dependencies"]

    lua = LuaRuntime(unpack_returned_tuples=True)
    loaded = lua.globals().package.loaded
    for path in sorted(root.rglob("*.lua")):
        lua.compile(path.read_text(encoding="utf-8-sig"), name=str(path))
    source = (root / "scripts/lib/diagnostics.lua").read_text(encoding="utf-8-sig")
    loaded["lib.diagnostics"] = lua.execute(source, name="lib.diagnostics")
    display_suite = lua.execute((root / "tests/display_spec.lua").read_text(encoding="utf-8-sig"))
    display_count = int(display_suite(loaded["lib.diagnostics"]))
    hud_suite = lua.execute((root / "tests/hud_spec.lua").read_text(encoding="utf-8-sig"))
    hud_count = int(hud_suite(loaded["lib.diagnostics"], (root / "scripts/main.lua").read_text(encoding="utf-8-sig")))
    print(f"display: {display_count} assertions passed")
    print(f"hud: {hud_count} assertions passed")
    print("PASS: manifest, dependency, Lua 5.2 syntax and formula checks")


if __name__ == "__main__":
    main()
