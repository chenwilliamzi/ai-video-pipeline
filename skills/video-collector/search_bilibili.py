#!/usr/bin/env python3
"""B站视频搜索模块 - 通过B站搜索API搜索相关视频"""

import argparse
import json
import os
import sys
import time
import urllib.request
import urllib.parse
import urllib.error
from datetime import datetime, timedelta

# B站搜索API
BILIBILI_SEARCH_URL = "https://api.bilibili.com/x/web-interface/search/type"
BILIBILI_VIDEO_INFO_URL = "https://api.bilibili.com/x/web-interface/view"


def search_bilibili(keyword, page=1, page_size=20, search_type="video"):
    """搜索B站视频"""
    params = {
        "keyword": keyword,
        "page": page,
        "page_size": page_size,
        "search_type": search_type,
        "order": "click",  # 按播放量排序
    }

    url = f"{BILIBILI_SEARCH_URL}?{urllib.parse.urlencode(params)}"

    req = urllib.request.Request(url)
    req.add_header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
    req.add_header("Referer", "https://www.bilibili.com")

    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.loads(resp.read().decode("utf-8"))
    except Exception as e:
        print(f"[ERROR] 搜索B站失败: {e}", file=sys.stderr)
        return []

    if data.get("code") != 0:
        print(f"[ERROR] B站API返回错误: {data.get('message', 'unknown')}", file=sys.stderr)
        return []

    results = data.get("data", {}).get("result", [])
    videos = []

    for item in results:
        try:
            # B站搜索结果中bvid在title标签中或直接提供
            bvid = item.get("bvid", "")
            if not bvid:
                continue

            play_count = item.get("play", 0)
            if isinstance(play_count, str):
                play_count = int(play_count.replace(",", "")) if play_count.replace(",", "").isdigit() else 0

            video_info = {
                "video_id": bvid,
                "platform": "bilibili",
                "title": item.get("title", "").replace('<em class="keyword">', "").replace("</em>", ""),
                "description": item.get("description", ""),
                "author": item.get("author", ""),
                "view_count": play_count,
                "like_count": item.get("like", 0),
                "duration_str": item.get("duration", "0:00"),
                "tags": item.get("tag", "").split(",") if item.get("tag") else [],
                "url": f"https://www.bilibili.com/video/{bvid}",
                "pubdate": item.get("pubdate", 0),
                "thumbnail": item.get("pic", "").replace("//", "https://"),
            }
            videos.append(video_info)
        except Exception as e:
            print(f"[WARN] 解析视频信息失败: {e}", file=sys.stderr)
            continue

    return videos


def search_and_filter(keyword, max_results=10, min_views=0, date_range_days=None, max_pages=5):
    """搜索并过滤视频"""
    all_videos = []
    page = 1

    while len(all_videos) < max_results and page <= max_pages:
        videos = search_bilibili(keyword, page=page, page_size=20)
        if not videos:
            break

        for v in videos:
            # 播放量过滤
            if min_views > 0 and v["view_count"] < min_views:
                continue

            # 日期过滤
            if date_range_days and v.get("pubdate", 0) > 0:
                pub_date = datetime.fromtimestamp(v["pubdate"])
                if pub_date < datetime.now() - timedelta(days=date_range_days):
                    continue

            # 去重
            if not any(ev["video_id"] == v["video_id"] for ev in all_videos):
                all_videos.append(v)

        page += 1
        time.sleep(1)  # 避免请求过快

        if len(videos) < 20:
            break

    return all_videos[:max_results]


def main():
    parser = argparse.ArgumentParser(description="搜索B站视频")
    parser.add_argument("--keyword", required=True, help="搜索关键词")
    parser.add_argument("--max-results", type=int, default=10, help="最大结果数")
    parser.add_argument("--min-views", type=int, default=0, help="最低播放量")
    parser.add_argument("--date-range-days", type=int, default=None, help="日期范围（天）")
    parser.add_argument("--output", default="/workspace/data/raw_videos", help="输出目录")

    args = parser.parse_args()

    print(f"[INFO] 搜索B站: keyword='{args.keyword}', max={args.max_results}, min_views={args.min_views}")

    videos = search_and_filter(
        keyword=args.keyword,
        max_results=args.max_results,
        min_views=args.min_views,
        date_range_days=args.date_range_days,
    )

    print(f"[INFO] 找到 {len(videos)} 个视频")

    # 保存搜索结果
    os.makedirs(args.output, exist_ok=True)
    result_file = os.path.join(args.output, f"search_results_{args.keyword}_{int(time.time())}.json")
    with open(result_file, "w", encoding="utf-8") as f:
        json.dump(videos, f, ensure_ascii=False, indent=2)

    print(f"[INFO] 搜索结果已保存: {result_file}")

    for i, v in enumerate(videos, 1):
        print(f"  {i}. [{v['video_id']}] {v['title']} ({v['view_count']}播放)")


if __name__ == "__main__":
    main()
