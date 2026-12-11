"""Run meaningful Lua 5.2 checks without launching Unity or touching saves."""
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
    assert manifest["id"] == "gof2_collision_damage"
    assert manifest["name"] == "GoF2 Re 敌我碰撞伤害"
    assert manifest["version"] == "1.0.2"
    defaults = json.loads((root / "data/settings.json").read_text(encoding="utf-8-sig"))
    assert defaults["maxDamageFraction"] <= 0.5
    lua = LuaRuntime(unpack_returned_tuples=True)
    loaded = lua.globals().package.loaded
    for path in sorted(root.rglob("*.lua")):
        lua.compile(path.read_text(encoding="utf-8-sig"), name=str(path))
    for name in ("geometry", "balance", "native", "adapter", "runtime"):
        source = (root / f"scripts/lib/{name}.lua").read_text(encoding="utf-8-sig")
        loaded[f"lib.{name}"] = lua.execute(source, name=f"lib.{name}")
    total = 0
    suites = ["balance", "geometry", "adapter", "native", "runtime"]
    if (root / "tests/performance_spec.lua").is_file():
        suites.append("performance")
    for name in suites:
        path = root / f"tests/{name}_spec.lua"
        assert path.is_file(), f"missing offline suite: {name}"
        result = lua.execute(path.read_text(encoding="utf-8-sig"), name=str(path))
        if name == "balance":
            result = result(loaded["lib.balance"])
        elif name in ("runtime", "performance") and lua_type(result) == "function":
            result = result(loaded["lib.runtime"], loaded["lib.geometry"], loaded["lib.balance"],
                            (root / "scripts/main.lua").read_text(encoding="utf-8-sig"))
        elif lua_type(result) == "function":
            result = result(loaded[f"lib.{name}"])
        if isinstance(result, (int, float)):
            count = int(result)
        else:
            count = int(result["checks"])
        total += count
        print(f"{name}: {count} assertions passed")
    print(f"PASS: {total} assertions; Lua 5.2 syntax and manifest checked; no game launched")


if __name__ == "__main__":
    main()
