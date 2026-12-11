import json, os, io, sys
from PIL import Image

ROOT = r"C:\Users\Administrator\Desktop\LTX"
OUT  = r"C:\Users\Administrator\Desktop\LTX-iOS\preview"
os.makedirs(os.path.join(OUT, "covers"), exist_ok=True)

cat = json.load(open(os.path.join(ROOT, "data", "catalogue.json"), encoding="utf-8"))
picked = []
for it in cat["items"]:
    if len(picked) >= 12: break
    code = it.get("code", "")
    if not code: continue
    src = None
    d = os.path.join(ROOT, "images")
    for ext in (".jpg", ".jpeg", ".webp", ".png"):
        p = os.path.join(d, code + ext)
        if os.path.exists(p):
            src = p; break
    if not src: continue
    picked.append((it, src))

items = []
for i, (it, src) in enumerate(picked, start=1):
    img = Image.open(src).convert("RGB")
    w, h = img.size
    tw = 260
    img = img.resize((tw, max(1, int(h * tw / w))), Image.LANCZOS)
    img.save(os.path.join(OUT, "covers", f"{i}.jpg"), quality=82)
    o = dict(it)
    o["cover"] = f"http://127.0.0.1:8000/{i}.jpg"
    o.pop("shot", None)
    o.pop("subtitle", None)
    items.append(o)

payload = {"updated_at": cat.get("updated_at"), "total": len(items), "meta": None, "items": items}
json.dump(payload, open(os.path.join(OUT, "catalogue.json"), "w", encoding="utf-8"), ensure_ascii=False)
print("covers:", len(picked), "| codes:", ", ".join(x[0]["code"] for x in picked))