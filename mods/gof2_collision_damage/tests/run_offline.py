"""Run meaningful Lua 5.2 checks without launching Unity or touching saves."""
from __future__ import annotations

import argparse
import hashlib
import io
import zipfile
import json
import pathlib
import struct
import sys


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dependency-dir", type=pathlib.Path)
    parser.add_argument("--baseline", type=pathlib.Path, help="optional 1.2.5 ZIP for trajectory comparison")
    parser.add_argument("--report", type=pathlib.Path, help="save the trajectories as JSON outside the mod")
    args = parser.parse_args()
    if args.dependency_dir:
        sys.path.insert(0, str(args.dependency_dir.resolve()))
    from lupa.lua52 import LuaRuntime, lua_type
    from PIL import Image

    root = pathlib.Path(__file__).resolve().parents[1]
    manifest = json.loads((root / "mod.json").read_text(encoding="utf-8-sig"))
    assert manifest["id"] == "gof2_collision_damage"
    assert manifest["name"] == "GoF2 Re 冲撞作战系统"
    assert manifest["version"] == "2.1.1"
    assert manifest["version"] in (root/"scripts/main.lua").read_text(encoding="utf-8-sig")
    assert f'{manifest["name"]} {manifest["version"]}.zip' in (root/"README.md").read_text(encoding="utf-8-sig")
    preview = (root / manifest["preview"]).read_bytes()
    assert preview[:8] == b"\x89PNG\r\n\x1a\n"
    assert struct.unpack(">II", preview[16:24]) == (640, 360)
    items = json.loads((root / "items.json").read_text(encoding="utf-8-sig"))
    assert [item["id"] for item in items] == [f"inertial_ram_{n}" for n in (1, 2, 3)]
    for item, duration, cooldown, radius, range_m in zip(items, (15000, 20000, 25000), (20000, 15000, 10000), (48000, 72000, 96000), (2400, 3600, 4800)):
        assert item["base"] == 91 and item["stats"]["cabinSize"] == 0
        assert item["stats"]["device"] == 16
        assert item["stats"]["deviceDurationMs"] == duration
        assert item["stats"]["deviceCooldownMs"] == cooldown
        assert item["stats"]["deviceRadius"] == radius
        assert f"启动距离{range_m}米" in item["description"]["zh"]
        icon = (root / item["icon"]).read_bytes()
        assert icon.startswith(b"\x89PNG") and struct.unpack(">II", icon[16:24]) == (180,88)
        with Image.open(io.BytesIO(icon)) as im:
            assert im.mode == "RGBA" and im.size == (180,88)
            alpha = im.getchannel("A")
            assert all(alpha.getpixel((x,y)) == 0 for x in (0,179) for y in (0,87))
            assert sum(alpha.histogram()[10:239]) > 8000
            assert alpha.getpixel((90,44)) == 255
            r,g,b,a = im.getpixel((94,3))
            assert 0 < a < 220 and g > max(r,b)
        assert radius == range_m*20
        assert f"{range_m} m" in item["description"]["en"]
    assert len({(root / item["icon"]).read_bytes() for item in items}) == 3
    bank = json.loads((root / items[0]["fx"]["rite"]).read_text(encoding="utf8"))
    parts = ("start","appear","loop","end","absorb","fury","hit")
    assert len(bank) == 14
    textures, audio = set(), set()
    for slot in parts:
        assert 1 <= len(bank[slot]["emitters"]) <= 6
        for e in bank[slot]["emitters"]:
            assert min(e["life"]) > 0 and max(e["life"]) <= 0.6
            assert len(e["color"]) == 3 and len(e["alphaOverLife"]) <= 8
            assert len(e.get("bursts", [])) % 2 == 0
            assert not e.get("loop") and e.get("duration",0) <= 26
            assert sum(e.get("bursts", [])[1::2]) <= 64 and e.get("rate",0) <= 40
            if e.get("light"):
                assert e["light"] <= 800
                continue
            texture = root / e["image"]
            textures.add(texture.name)
            data = texture.read_bytes()
            assert data.startswith(b"\x89PNG") and struct.unpack(">II",data[16:24]) == (512,512)
        sound = ("vanish" if slot=="start" else slot)+"Sound"
        assert len(bank[sound]) == 1
        path = root / bank[sound][0]
        audio.add(path.name)
        content = path.read_bytes()
        assert content.startswith(b"OggS") and b"\x01vorbis" in content[:60]
        pos = content.index(b"\x01vorbis")+11
        assert content[pos] == 1 and struct.unpack_from("<I",content,pos+1)[0] == 48000
    assert len(audio) == 7 and len(textures) == 4
    assert (bank["absorbSound"],bank["furySound"],bank["hitSound"]) == (["fx/shield.ogg"],["fx/armor.ogg"],["fx/hull.ogg"])
    assert {p.name for p in (root/"fx").iterdir()} == audio | textures | {"ram.json"}
    for item, speed in zip(items, (360, 450, 540)):
        assert f"{speed}米/秒" in item["description"]["zh"]
        assert f"{speed} m/s" in item["description"]["en"]
    defaults = json.loads((root / "data/settings.json").read_text(encoding="utf-8-sig"))
    assert defaults["maxDamageFraction"] == 0.5
    assert defaults["damageDivisor"] == 500 and defaults["exponent"] == 1.5
    assert defaults["damageMultiplier"] == 1.0
    assert defaults["ramDamageMultiplier"] == 2.0
    assert defaults["soundVolume"] == defaults["effectScale"] == 1
    lua = LuaRuntime(unpack_returned_tuples=True)
    loaded = lua.globals().package.loaded
    for path in sorted(root.rglob("*.lua")):
        lua.compile(path.read_text(encoding="utf-8-sig"), name=str(path))
    for name in ("geometry", "balance", "native", "adapter", "runtime", "guidance", "feedback", "recovery", "ram_equipment"):
        source = (root / f"scripts/lib/{name}.lua").read_text(encoding="utf-8-sig")
        loaded[f"lib.{name}"] = lua.execute(source, name=f"lib.{name}")
    loaded["tests.equipment_fixture"] = lua.execute((root/"tests/equipment_fixture.lua").read_text(encoding="utf8"), name="fixture")
    balance = loaded["lib.balance"]
    fallback = balance.sanitizeConfig(None)
    for key, value in fallback.items():
        assert defaults[key] == value, f"packaged and fallback balance disagree on {key}"
    config = lua.table_from(defaults, recursive=True)
    for speed in (50, 100, 200, 240, 279, 332, 360, 450, 540, 630):
        request = balance.calculateDetailed(speed, 1, 1, 487, 520, config)
        fraction = min(1, 2*(speed/1000)**1.5)
        assert abs(request.requestedA - 487*fraction) < 1e-8
        assert abs(request.requestedB - 520*fraction) < 1e-8
        print(f"Equal weights, {speed:3d} m/s: {fraction:5.1%} -> pilot {request.requestedA:.2f}/487, target {request.requestedB:.2f}/520")
    for i, item in enumerate(items, 1):
        spec = loaded["lib.ram_equipment"].specs[i]
        assert spec.key == manifest["id"]+":"+item["id"]
        assert spec.range*20 == item["stats"]["deviceRadius"] and spec.duration*1000 == item["stats"]["deviceDurationMs"]
    total = 0
    suites = ["balance", "geometry", "adapter", "native", "runtime", "guidance", "equipment", "recovery", "feedback", "flight"]
    if (root / "tests/performance_spec.lua").is_file():
        suites.append("performance")
    for name in suites:
        path = root / f"tests/{name}_spec.lua"
        assert path.is_file(), f"missing offline suite: {name}"
        result = lua.execute(path.read_text(encoding="utf-8-sig"), name=str(path))
        if name == "balance":
            result = result(loaded["lib.balance"])
        elif name == "flight":
            simulator = result
            result = simulator(loaded["lib.ram_equipment"],False)
            reports = {manifest["version"]:result.results}
            if args.baseline:
                assert hashlib.sha256(args.baseline.read_bytes()).hexdigest()=="d8242f87a7924cdd03ff2b1eb31ad63508c25480455b364094c4f0d19cabde99"
                with zipfile.ZipFile(args.baseline) as archive:
                    old = lua.execute(archive.read("scripts/lib/ram_equipment.lua").decode("utf-8-sig"),name="1.2.5")
                reports["1.2.5"] = simulator(old,True).results
            details = {}
            for version,rows in reports.items():
                fixed = [r for r in rows.values() if r.fps>0]
                assert len(fixed)==90
                print(f"{version}: {sum(r.hit for r in fixed)}/90 within 4 m, geometric simulation only")
                if args.report:
                    details[version]=[]
                    for row in rows.values():
                        values = {k:v for k,v in row.items() if k!="trace"}
                        if row.trace:
                            values["trace"] = [list(point.values()) for point in row.trace.values()]
                        details[version].append(values)
            if args.report:
                args.report.write_text(json.dumps(details,ensure_ascii=False),encoding="utf8")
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
