#!/usr/bin/env python3
"""
diagnose_gallery.py — 把 PSN 云端图库的真实原始数据导出，用来定位
「重复图 / 坏图（无法加载、无法下载）」到底是哪一条、长什么样。

背景：目前只能从截图猜测。坏图可能是
  - 一条真实条目，其 screenshotUrl/downloadUrl 为空（转码失败/已过期）
  - 同一条目在翻页时被重复返回（id 不同或相同）
  - preview 图 URL 失效（HTTP 403/404）
只看界面无法区分，必须看原始 JSON。

用法:
    python3 diagnose_gallery.py --npsso <NPSSO>            # 交互取 token
    python3 diagnose_gallery.py --token <access_token>      # 已有 token
    python3 diagnose_gallery.py --out gallery_dump.json     # 指定输出

它会：
  1. 反复翻页直到结束（同时尝试多种分页参数，报告哪种真能翻页）
  2. 打印每一条的 id / uploadDate / ugcType / fileSize / 三个资源 URL 是否为空
  3. 标出可疑条目：无任何可下载资源的、id 重复的、preview 相同的
  4. 对可疑条目的 preview 做 HEAD 请求，确认是 403/404 还是能取
  5. 落地完整 JSON 供进一步分析

NPSSO 获取：浏览器登录 playstation.com 后打开
    https://ca.account.sony.com/api/v1/ssocookie
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime

CLIENT_ID = "09515159-7237-4370-9b40-3806e67c0891"
CLIENT_SECRET = "ucPjka5tntB2KqsP"
SCOPE = "psn:mobile.v2.core psn:clientapp"
SERVICE_ENTITY = "urn:service-entity:psn"
TOKEN_URL = "https://ca.account.sony.com/api/authz/v3/oauth/token"
BASE = "https://m.np.playstation.com/api/gameMediaService/v2/c2s/category/cloudMediaGallery/ugcType/all"

APP_VERSION = "26.4.0"
AUTH_UA = "com.sony.snei.np.android.sso.share.oauth.versa.USER_AGENT"
OKHTTP_UA = "okhttp/4.12.0"


def http(method, url, headers, data=None, timeout=45):
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, dict(r.headers), r.read()
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read()
    except Exception as e:  # DNS/连接失败
        return 0, {}, str(e).encode()


def get_token_from_npsso(npsso: str) -> str:
    payload = urllib.parse.urlencode({
        "token_format": "jwt",
        "grant_type": "sso_token",
        "npsso": npsso,
        "scope": SCOPE,
        "service_entity": SERVICE_ENTITY,
    }).encode()
    basic = base64.b64encode(f"{CLIENT_ID}:{CLIENT_SECRET}".encode()).decode()
    code, _, body = http("POST", TOKEN_URL, {
        "User-Agent": AUTH_UA,
        "Content-Type": "application/x-www-form-urlencoded",
        "Authorization": f"Basic {basic}",
    }, payload)
    doc = json.loads(body.decode() or "{}")
    if code != 200 or "access_token" not in doc:
        raise SystemExit(f"NPSSO 兑换失败 (HTTP {code}): {doc.get('error_description')}")
    return doc["access_token"]


def headers_for(token: str) -> dict:
    return {
        "authorization": f"Bearer {token}",
        "accept-language": "en-US",
        "user-agent": OKHTTP_UA,
        "x-psn-app-ver": APP_VERSION,
        "x-psn-request-id": "00000000-0000-4000-8000-000000000000",
        "x-psn-sampled": "0",
        "x-psn-span-id": os.urandom(8).hex(),
        "x-psn-trace-id": os.urandom(8).hex(),
    }


def fetch_page(token: str, params: dict):
    url = BASE + "?" + urllib.parse.urlencode(params)
    code, _, body = http("GET", url, headers_for(token))
    if code != 200:
        return None, f"HTTP {code}: {body[:160]!r}"
    try:
        return json.loads(body.decode()), None
    except Exception as e:
        return None, f"JSON 解析失败: {e}"


CANDIDATE_PARAMS = ["cursorMark", "cursor", "nextCursorMark", "start", "startIndex", "offset"]


def walk_all(token: str, limit: int = 50, max_pages: int = 40):
    """翻页取全部，必要时尝试多个参数名。返回 (items, 使用的参数名, 每页条数日志)。"""
    first, err = fetch_page(token, {"limit": limit, "includeTokenizedUrls": "true"})
    if err:
        raise SystemExit(f"第一页就失败: {err}")

    items = list(first.get("ugcDocument") or [])
    log = [f"第1页: {len(items)} 条, nextCursorMark={first.get('nextCursorMark')!r}, "
           f"limit={first.get('limit')!r}"]

    cursor = first.get("nextCursorMark")
    if cursor in (None, "", "-1"):
        return items, None, log

    working = None
    page = 1
    while cursor not in (None, "", "-1") and page < max_pages:
        advanced = False
        for param in ([working] if working else []) + [p for p in CANDIDATE_PARAMS if p != working]:
            if param in ("start", "startIndex", "offset"):
                value = len(items)
            else:
                value = cursor
            doc, err = fetch_page(token, {
                "limit": limit,
                "includeTokenizedUrls": "true",
                param: value,
            })
            if err:
                log.append(f"  参数 {param}: {err}")
                continue
            incoming = doc.get("ugcDocument") or []
            new = [i for i in incoming if i.get("id") not in {x.get("id") for x in items}]
            if new:
                items.extend(new)
                cursor = doc.get("nextCursorMark")
                working = param
                page += 1
                advanced = True
                log.append(f"第{page}页: 参数={param} 返回 {len(incoming)} 条, "
                           f"新增 {len(new)} 条, next={cursor!r}")
                break
            else:
                log.append(f"  参数 {param}: 返回 {len(incoming)} 条但无新增"
                           f" (next={doc.get('nextCursorMark')!r})")
        if not advanced:
            log.append(f"  所有参数均无法推进，停止于 {len(items)} 条")
            break
    return items, working, log


def probe_url(url: str | None, token: str) -> str:
    """对 preview 做一次 HEAD/GET，报告状态码。"""
    if not url:
        return "缺失"
    code, hdrs, _ = http("HEAD", url, {"User-Agent": OKHTTP_UA}, timeout=20)
    if code in (403, 404):
        return f"HTTP {code}"
    if code == 200:
        return "OK"
    # 有些 CDN 不支持 HEAD，退回带 Range 的 GET
    code2, _, body = http("GET", url, {"User-Agent": OKHTTP_UA, "Range": "bytes=0-0"}, timeout=20)
    return f"HEAD {code} / GET {code2}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--npsso")
    ap.add_argument("--token")
    ap.add_argument("--limit", type=int, default=50)
    ap.add_argument("--out", default="gallery_dump.json")
    ap.add_argument("--probe", action="store_true", help="对可疑条目做 URL 探测（较慢）")
    args = ap.parse_args()

    token = args.token
    if not token:
        npsso = args.npsso or input("NPSSO: ").strip()
        if not npsso:
            raise SystemExit("需要 NPSSO 或 --token")
        print("== 换取 token ==")
        token = get_token_from_npsso(npsso)
        print("  ok\n")

    print("== 翻页取全量 ==")
    items, working, log = walk_all(token, limit=args.limit)
    for line in log:
        print("  " + line)
    print(f"\n  共 {len(items)} 条；实际生效的分页参数: {working or '（无，只有一页）'}\n")

    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(items, f, ensure_ascii=False, indent=2)
    print(f"原始数据已保存到 {args.out}\n")

    # ---- 分析 ----
    def field(i, k):
        return i.get(k)

    def has_asset(i):
        return any((i.get(k) or "").strip() for k in
                   ("screenshotUrl", "videoUrl", "downloadUrl"))

    print("== 逐条概览 ==")
    print(f"{'#':>3} {'id':<24} {'uploadDate':<20} {'type':<6} {'size':>10} "
          f"{'shot':<5}{'video':<6}{'dl':<5} {'previewPath'}")
    for n, i in enumerate(items, 1):
        prev = i.get("smallPreviewImage") or ""
        prev_path = urllib.parse.urlparse(prev).path if prev else "(空)"
        print(f"{n:>3} {(i.get('id') or '')[:24]:<24} "
              f"{(i.get('uploadDate') or '')[:19]:<20} "
              f"{str(i.get('ugcType')):<6} "
              f"{str(i.get('fileSize') or ''):>10} "
              f"{'Y' if i.get('screenshotUrl') else '-':<5}"
              f"{'Y' if i.get('videoUrl') else '-':<6}"
              f"{'Y' if i.get('downloadUrl') else '-':<5} "
              f"{prev_path}")

    # ---- 可疑条目 ----
    print("\n== 可疑条目 ==")
    suspects = []

    no_asset = [i for i in items if not has_asset(i)]
    if no_asset:
        print(f"\n[1] 无任何可下载资源 ({len(no_asset)} 条) —— 这些就是「坏图」候选：")
        for i in no_asset:
            print(f"   id={i.get('id')} date={i.get('uploadDate')} "
                  f"title={i.get('sceTitleName')!r} "
                  f"ugcType={i.get('ugcType')} fileSize={i.get('fileSize')} "
                  f"transcode={i.get('transcodeStatus')}")
            suspects.append(i)

    ids = [i.get("id") for i in items]
    dup_ids = {x for x in ids if ids.count(x) > 1}
    if dup_ids:
        print(f"\n[2] id 完全重复 ({len(dup_ids)} 个) —— 翻页重叠：")
        for d in dup_ids:
            print(f"   {d} × {ids.count(d)}")

    prevs = [(i.get("smallPreviewImage") or "") for i in items]
    dup_prev = {x for x in prevs if x and prevs.count(x) > 1}
    if dup_prev:
        print(f"\n[3] preview URL 相同 ({len(dup_prev)} 个) —— 不同 id 指向同一张预览：")
        for p in dup_prev:
            owners = [i for i in items if (i.get("smallPreviewImage") or "") == p]
            print(f"   {urllib.parse.urlparse(p).path}")
            for o in owners:
                print(f"      id={o.get('id')} date={o.get('uploadDate')} "
                      f"has_asset={has_asset(o)}")

    # ---- 探测 ----
    if args.probe and suspects:
        print("\n== 探测可疑条目的 preview 是否可取 ==")
        for i in suspects:
            status = probe_url(i.get("smallPreviewImage"), token)
            print(f"   id={i.get('id')} preview -> {status}")
    elif suspects:
        print("\n（加 --probe 可进一步测试这些条目的 preview URL 是否 403/404）")

    print("\n== 结论提示 ==")
    if no_asset:
        print("  坏图来自「服务端列出了条目但没有给出资源 URL」，属于 Sony 侧的数据，" )
        print("  客户端无法下载。合理做法是过滤掉或明显标注，而不是显示成错误图标。")
    if dup_ids or dup_prev:
        print("  重复图来自服务端在翻页时重复返回同一条目（按 id 或按 preview 都能识别）。")
    if not no_asset and not dup_ids and not dup_prev:
        print("  本次未发现异常；请把 dump 文件发我进一步看。")


if __name__ == "__main__":
    main()
