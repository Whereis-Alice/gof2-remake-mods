"""Validate the wheel camera mod with Lua 5.2; never launch the game."""
from __future__ import annotations

import argparse
import json
import pathlib
import sys


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dependency-dir", type=pathlib.Path)
    args = parser.parse_args()
    if args.dependency_dir:
        sys.path.insert(0, str(args.dependency_dir.resolve()))
    from lupa.lua52 import LuaRuntime, lua_type

    root = pathlib.Path(__file__).resolve().parents[1]
    manifest = json.loads((root / "mod.json").read_text(encoding="utf-8-sig"))
    assert manifest["id"] == "gof2_mousewheel_camera"
    assert manifest["name"] == "GoF2 Re 滚轮自由镜头"
    assert manifest["version"] == "1.0.2"
    settings = json.loads((root / "data/settings.json").read_text(encoding="utf-8-sig"))
    assert 0 < settings["minScale"] <= 1 <= settings["maxScale"] <= 100
    lua = LuaRuntime(unpack_returned_tuples=True)
    modules = {}
    for path in sorted(root.rglob("*.lua")):
        lua.compile(path.read_text(encoding="utf-8-sig"), name=str(path))
    for name in ("zoom", "adapter", "camera"):
        source = (root / f"scripts/lib/{name}.lua").read_text(encoding="utf-8-sig")
        modules[name] = lua.execute(source, name=f"lib.{name}")
        lua.globals().package.loaded[f"lib.{name}"] = modules[name]
    total = 0
    for name in ("zoom", "adapter", "runtime"):
        path = root / f"tests/{name}_spec.lua"
        result = lua.execute(path.read_text(encoding="utf-8-sig"), name=str(path))
        if lua_type(result) == "function":
            if name == "runtime":
                result = result(modules["camera"], modules["zoom"],
                                (root / "scripts/main.lua").read_text(encoding="utf-8-sig"))
            else:
                result = result(modules[name])
        count = int(result) if isinstance(result, (int, float)) else int(result["checks"])
        total += count
        print(f"{name}: {count} assertions passed")
    print(f"PASS: {total} assertions; Lua 5.2 syntax and manifest checked; no game launched")


if __name__ == "__main__":
    main()
