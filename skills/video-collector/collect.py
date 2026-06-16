#!/usr/bin/env python3
"""一键收集模块 - 根据配置搜索并下载热门短视频"""

import argparse
import json
import os
import sys
import time

# 添加脚本目录到路径
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)

from search_bilibili import search_and_filter
from download import download_video


def collect_from_config(config_path, output_dir):
    """根据配置文件收集视频"""
    with open(config_path, "r", encoding="utf-8") as f:
        config = json.load(f)

    keywords = config.get("keywords", ["企业AI落地"])
    platforms = config.get("platforms", ["bilibili"])
    max_per_keyword = config.get("max_videos_per_keyword", 5)
    min_views = config.get("min_views", 10000)
    date_range = config.get("date_range_days", 7)
    quality = config.get("download_quality", "best[height<=720]")

    all_videos = []
    downloaded = []

    # 搜索
    for keyword in keywords:
        print(f"\n{'='*60}")
        print(f"[INFO] 搜索关键词: {keyword}")

        if "bilibili" in platforms:
            videos = search_and_filter(
                keyword=keyword,
                max_results=max_per_keyword,
                min_views=min_views,
                date_range_days=date_range,
            )
            all_videos.extend(videos)
            print(f"[INFO] B站找到 {len(videos)} 个视频")

        # 抖音和快手通过yt-dlp搜索
        if "douyin" in platforms:
            print(f"[INFO] 抖音搜索暂不支持API，请手动添加视频URL")

        if "kuaishou" in platforms:
            print(f"[INFO] 快手搜索暂不支持API，请手动添加视频URL")

        time.sleep(2)  # 避免请求过快

    # 去重
    seen_ids = set()
    unique_videos = []
    for v in all_videos:
        if v["video_id"] not in seen_ids:
            seen_ids.add(v["video_id"])
            unique_videos.append(v)

    print(f"\n{'='*60}")
    print(f"[INFO] 总计找到 {len(unique_videos)} 个不重复视频")

    # 下载
    for i, video in enumerate(unique_videos, 1):
        print(f"\n[{i}/{len(unique_videos)}] 下载: {video['title']}")
        try:
            result = download_video(video["url"], output_dir, quality)
            if result:
                downloaded.append({
                    "video_id": video["video_id"],
                    "path": result,
                    "status": "success",
                })
            else:
                downloaded.append({
                    "video_id": video["video_id"],
                    "status": "failed",
                })
        except Exception as e:
            print(f"[ERROR] 下载异常: {e}", file=sys.stderr)
            downloaded.append({
                "video_id": video["video_id"],
                "status": "error",
                "error": str(e),
            })

    # 汇总
    success_count = sum(1 for d in downloaded if d["status"] == "success")
    print(f"\n{'='*60}")
    print(f"[RESULT] 下载完成: 成功 {success_count}/{len(unique_videos)}")

    return downloaded


def main():
    parser = argparse.ArgumentParser(description="一键收集短视频")
    parser.add_argument("--config", default="/workspace/config/keywords.json", help="配置文件路径")
    parser.add_argument("--output", default="/workspace/data/raw_videos", help="输出目录")

    args = parser.parse_args()
    collect_from_config(args.config, args.output)


if __name__ == "__main__":
    main()
