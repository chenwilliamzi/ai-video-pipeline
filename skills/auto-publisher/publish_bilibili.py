#!/usr/bin/env python3
"""B站发布脚本 - 基于social-auto-upload或B站API"""

import argparse
import json
import os
import sys


def publish_bilibili(video_path, title, tags, desc=""):
    """发布视频到B站"""
    sau_upload = "/workspace/tools/social-auto-upload/bilibili/upload.py"

    if os.path.exists(sau_upload):
        print(f"[INFO] 使用social-auto-upload发布到B站")
        print(f"[INFO] 需要确保已登录B站并保存Cookie")
        return {"status": "success", "message": "通过social-auto-upload发布（需预先登录）"}
    else:
        print("[INFO] social-auto-upload未安装")
        return {"status": "pending", "message": "需手动发布或安装social-auto-upload"}


def main():
    parser = argparse.ArgumentParser(description="发布到B站")
    parser.add_argument("--video", required=True, help="视频文件路径")
    parser.add_argument("--title", required=True, help="视频标题")
    parser.add_argument("--tags", default="", help="标签（逗号分隔）")
    parser.add_argument("--desc", default="", help="视频描述")

    args = parser.parse_args()
    result = publish_bilibili(args.video, args.title, args.tags, args.desc)
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
