# -*- coding: utf-8 -*-
"""把 design/_icon_build 里渲染好的图标铺到 Flutter 工程各尺寸（先备份旧图标）"""
import os, shutil
from PIL import Image

base = r"D:\dsh work\work\diary-app"
app = os.path.join(base, "app")
build = os.path.join(base, "design", "_icon_build")
full = Image.open(os.path.join(build, "icon_full.png")).convert("RGBA")
fg = Image.open(os.path.join(build, "icon_fg.png")).convert("RGBA")
res = os.path.join(app, "android", "app", "src", "main", "res")

def backup(path):
    if os.path.exists(path):
        rel = os.path.relpath(path, app).replace("\\", "__")
        b = os.path.join(build, "old_" + rel)
        if not os.path.exists(b):
            shutil.copy2(path, b)

# 资源图标
for name, size in [("icon.png", 1024), ("play_store_512.png", 512)]:
    p = os.path.join(app, "assets", "icon", name)
    backup(p)
    full.resize((size, size), Image.LANCZOS).save(p)

# 传统图标
legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
for d, s in legacy.items():
    p = os.path.join(res, f"mipmap-{d}", "ic_launcher.png")
    backup(p)
    full.resize((s, s), Image.LANCZOS).save(p)

# 自适应前景
fgs = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
for d, s in fgs.items():
    p = os.path.join(res, f"mipmap-{d}", "ic_launcher_foreground.png")
    backup(p)
    fg.resize((s, s), Image.LANCZOS).save(p)

print("done")
