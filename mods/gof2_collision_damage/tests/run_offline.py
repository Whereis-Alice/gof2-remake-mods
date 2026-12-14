"""Run meaningful Lua 5.2 checks without launching Unity or touching saves."""
from __future__ import annotations

import argparse
import json
import pathlib
import struct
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
    assert manifest["name"] == "GoF2 Re 冲撞作战系统"
    assert manifest["version"] == "1.2.1"
    preview = (root / manifest["preview"]).read_bytes()
    assert preview[:8] == b"\x89PNG\r\n\x1a\n"
    assert struct.unpack(">II", preview[16:24]) == (640, 360)
    items = json.loads((root / "items.json").read_text(encoding="utf-8-sig"))
    assert [item["id"] for item in items] == [f"inertial_ram_{n}" for n in (1, 2, 3)]
    for item, duration, cooldown, radius, range_m in zip(items, (15000, 20000, 25000), (20000, 15000, 10000), (16000, 24000, 32000), (800, 1200, 1600)):
        assert item["base"] == 91 and item["stats"]["cabinSize"] == 0
        assert item["stats"]["device"] == 16
        assert item["stats"]["deviceDurationMs"] == duration
        assert item["stats"]["deviceCooldownMs"] == cooldown
        assert item["stats"]["deviceRadius"] == radius
        assert f"最大制导距离{range_m}米" in item["description"]["zh"]
        assert item["icon"] in ("gof2:item_071", "gof2:item_073", "gof2:item_195")
    for item, speed in zip(items, (360, 450, 540)):
        assert f"{speed}米/秒" in item["description"]["zh"]
        assert f"{speed} m/s" in item["description"]["en"]
    defaults = json.loads((root / "data/settings.json").read_text(encoding="utf-8-sig"))
    assert defaults["maxDamageFraction"] <= 0.5
    assert defaults["damageDivisor"] == 500 and defaults["exponent"] == 1.5
    assert defaults["damageMultiplier"] == 10.0
    assert defaults["enemyDamageMultiplier"] == 2.0
    lua = LuaRuntime(unpack_returned_tuples=True)
    loaded = lua.globals().package.loaded
    for path in sorted(root.rglob("*.lua")):
        lua.compile(path.read_text(encoding="utf-8-sig"), name=str(path))
    for name in ("geometry", "balance", "native", "adapter", "runtime", "ram_equipment"):
        source = (root / f"scripts/lib/{name}.lua").read_text(encoding="utf-8-sig")
        loaded[f"lib.{name}"] = lua.execute(source, name=f"lib.{name}")
    total = 0
    suites = ["balance", "geometry", "adapter", "native", "runtime", "equipment"]
    if (root / "tests/performance_spec.lua").is_file():
        suites.append("performance")
    for name in suites:
        path = root / f"tests/{name}_spec.lua"
        assert path.is_file(), f"missing offline suite: {name}"
        result = lua.execute(path.read_text(encoding="utf-8-sig"), name=str(path))
        if name == "balance":
            result = result(loaded["lib.balance"])
        elif name == "equipment":
            result = result(loaded["lib.ram_equipment"])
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
