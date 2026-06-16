#!/usr/bin/env python3
"""视频下载模块 - 使用yt-dlp下载视频"""

import argparse
import json
import os
import sys
import subprocess
from datetime import datetime


def download_video(url, output_dir, quality="best[height<=720]"):
    """使用yt-dlp下载视频"""
    video_id = None

    # 先获取视频信息
    print(f"[INFO] 获取视频信息: {url}")
    info_cmd = [
        "yt-dlp",
        "--dump-json",
        "--no-download",
        url,
    ]

    try:
        result = subprocess.run(info_cmd, capture_output=True, text=True, timeout=30)
        if result.returncode != 0:
            print(f"[ERROR] 获取视频信息失败: {result.stderr}", file=sys.stderr)
            return None
        info = json.loads(result.stdout)
        video_id = info.get("id", info.get("bvid", "unknown"))
    except Exception as e:
        print(f"[ERROR] 获取视频信息异常: {e}", file=sys.stderr)
        # 尝试从URL提取ID
        video_id = url.split("/")[-1].split("?")[0]

    # 创建输出目录
    video_dir = os.path.join(output_dir, video_id)
    os.makedirs(video_dir, exist_ok=True)

    # 检查是否已下载
    video_file = os.path.join(video_dir, "video.mp4")
    if os.path.exists(video_file) and os.path.getsize(video_file) > 0:
        print(f"[INFO] 视频已存在，跳过: {video_id}")
        return video_dir

    # 下载视频
    print(f"[INFO] 下载视频: {video_id}")
    download_cmd = [
        "yt-dlp",
        "-f", quality,
        "-o", os.path.join(video_dir, "video.%(ext)s"),
        "--write-thumbnail",
        "--write-info-json",
        "--no-playlist",
        "--retries", "3",
        "--fragment-retries", "3",
        url,
    ]

    try:
        result = subprocess.run(download_cmd, capture_output=True, text=True, timeout=300)
        if result.returncode != 0:
            print(f"[ERROR] 下载失败: {result.stderr}", file=sys.stderr)
            return None
    except subprocess.TimeoutExpired:
        print(f"[ERROR] 下载超时: {video_id}", file=sys.stderr)
        return None

    # 重命名文件为标准格式
    for f in os.listdir(video_dir):
        fpath = os.path.join(video_dir, f)
        if f.endswith(".mp4") and f != "video.mp4":
            os.rename(fpath, os.path.join(video_dir, "video.mp4"))
        elif f.endswith(".webm") and not os.path.exists(os.path.join(video_dir, "video.mp4")):
            os.rename(fpath, os.path.join(video_dir, "video.mp4"))
        elif f.endswith(".info.json"):
            # 读取并转换为标准metadata格式
            try:
                with open(fpath, "r", encoding="utf-8") as fp:
                    raw_info = json.load(fp)
                metadata = {
                    "video_id": video_id,
                    "platform": "bilibili" if "bilibili" in url else "other",
                    "title": raw_info.get("title", ""),
                    "description": raw_info.get("description", ""),
                    "author": raw_info.get("uploader", raw_info.get("channel", "")),
                    "view_count": raw_info.get("view_count", 0),
                    "like_count": raw_info.get("like_count", 0),
                    "duration": raw_info.get("duration", 0),
                    "tags": raw_info.get("tags", []),
                    "url": url,
                    "downloaded_at": datetime.now().isoformat(),
                }
                metadata_file = os.path.join(video_dir, "metadata.json")
                with open(metadata_file, "w", encoding="utf-8") as fp:
                    json.dump(metadata, fp, ensure_ascii=False, indent=2)
                os.remove(fpath)  # 删除原始info.json
            except Exception as e:
                print(f"[WARN] 转换元数据失败: {e}", file=sys.stderr)
        elif f.endswith((".jpg", ".png", ".webp")) and "thumbnail" not in f:
            pass
        elif "thumbnail" in f.lower() or "thumb" in f.lower():
            ext = f.split(".")[-1]
            os.rename(fpath, os.path.join(video_dir, f"thumbnail.{ext}"))

    print(f"[INFO] 下载完成: {video_dir}")
    return video_dir


def main():
    parser = argparse.ArgumentParser(description="下载短视频")
    parser.add_argument("--url", required=True, help="视频URL")
    parser.add_argument("--output", default="/workspace/data/raw_videos", help="输出目录")
    parser.add_argument("--quality", default="best[height<=720]", help="下载画质")

    args = parser.parse_args()
    result = download_video(args.url, args.output, args.quality)
    if result:
        print(f"[SUCCESS] 视频已保存到: {result}")
    else:
        print("[FAILED] 下载失败", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
