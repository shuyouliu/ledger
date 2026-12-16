# -*- coding: utf-8 -*-
"""从演示账本里去掉「示例账目」这本，只留两本，方便上架截图一屏放完合伙人。"""
import json
import sys

src = r"D:\mywork\ledger\.live.demo.json"
dst = r"D:\mywork\ledger\.live.demo2.json"

with open(src, "r", encoding="utf-8") as f:
    data = json.load(f)

books = data["books"]
keep = [b for b in books if b.get("name") != "示例账目"]
data["books"] = keep
if data.get("currentId") not in [b["id"] for b in keep]:
    data["currentId"] = keep[0]["id"]

with open(dst, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False, separators=(",", ":"))

out = []
for b in keep:
    d = b.get("data", {})
    out.append("%s | id=%s | %d 笔 | %d 账号 | current=%s" % (
        b.get("name"), b["id"], len(d.get("entries", [])), len(d.get("accounts", [])),
        b["id"] == data.get("currentId")))
print("\n".join(out))
