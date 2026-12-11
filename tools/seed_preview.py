# 在 CI 模拟器里生成样例库：封面/截图写成 file:// 绝对路径，避免依赖网络
import json, os, sys, shutil

data_dir = sys.argv[1]                      # 模拟器 app 的 data container
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
preview = os.path.join(root, "preview")

dst = os.path.join(data_dir, "Library", "Application Support", "LTX")
covers = os.path.join(dst, "covers")
shots = os.path.join(dst, "shots")
os.makedirs(covers, exist_ok=True)
os.makedirs(shots, exist_ok=True)

for name in os.listdir(os.path.join(preview, "covers")):
    shutil.copy(os.path.join(preview, "covers", name), os.path.join(covers, name))

shot_src = os.path.join(preview, "shots")
shot_names = sorted(os.listdir(shot_src)) if os.path.isdir(shot_src) else []
for name in shot_names:
    shutil.copy(os.path.join(shot_src, name), os.path.join(shots, name))

cat = json.load(open(os.path.join(preview, "catalogue.json"), encoding="utf-8"))
for i, item in enumerate(cat["items"], start=1):
    item["cover"] = "file://" + os.path.join(covers, f"{i}.jpg")
    if shot_names:
        # 按序号轮流用几张真实截图，保证详情页有"截图"区块
        item["shot"] = "file://" + os.path.join(shots, shot_names[(i - 1) % len(shot_names)])

json.dump(cat, open(os.path.join(dst, "catalogue.json"), "w", encoding="utf-8"), ensure_ascii=False)
print("seeded", len(cat["items"]), "items,", len(shot_names), "shots into", dst)