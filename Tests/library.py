"""材质库里每一份都齐：照片、颜色、出处、许可；字在底上看得清。Linux 上就能查"""
import json, pathlib, struct, sys

root = pathlib.Path(__file__).parent.parent / "Library"
bad = []


def size(p):
    d, i = p.read_bytes(), 2
    while i < len(d):
        n = struct.unpack(">H", d[i + 2:i + 4])[0]
        if d[i + 1] in (0xC0, 0xC1, 0xC2): return struct.unpack(">HH", d[i + 5:i + 9])[::-1]
        i += 2 + n


def light(c):
    l = [(v / 255) / 12.92 if v / 255 <= 0.04045 else ((v / 255 + 0.055) / 1.055) ** 2.4 for v in c]
    return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]


def contrast(a, b):
    a, b = sorted((light(a), light(b)), reverse=True)
    return (a + 0.05) / (b + 0.05)


ids = [m["id"] for m in json.loads((root / "catalog.json").read_text())["materials"]]
for i in ids:
    f = root / i
    j = json.loads((f / "material.json").read_text())
    look = {k: v.get("value", v) if isinstance(v, dict) else v for k, v in j["look"].items()}
    s = j.get("source", {})
    if j["format"] != "word-material" or j["id"] != i: bad.append(f"{i}: 格式不对")
    if not all(s.get(k) for k in ("work", "name", "license") + (() if look.get("pure") or i in ("su", "qi", "dusk") else ("url",))): bad.append(f"{i}: 出处不全")
    for n in ("base.jpg", "height.jpg"):
        w, h = size(f / n)
        if min(w, h) < 512: bad.append(f"{i}/{n}: 太小 {w}x{h}")
    c = contrast(look["base"], look["text"])
    # 正文 20 点，标准要求 3 以上，这里要到 4
    print(i, "字和底的对比", round(c, 1))
    if c < 4: bad.append(f"{i}: 字看不清 {c:.1f}")
for i in __import__("re").findall(r'Skin\(id: "([\w-]+)"', (root.parent / "Sources/Skins.swift").read_text()):
    if not (root / "skins" / f"{i}.jpg").exists(): bad.append(f"字的材质 {i} 没有样子图")
print("\n".join(bad) or f"{len(ids)} 份都齐")
sys.exit(bool(bad))
