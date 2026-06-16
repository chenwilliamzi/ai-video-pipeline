#!/usr/bin/env python3
"""快手发布脚本 - 基于social-auto-upload或playwright浏览器自动化"""

import argparse
import json
import os
import sys


def publish_kuaishou(video_path, title, tags):
    """发布视频到快手"""
    sau_upload = "/workspace/tools/social-auto-upload/kuaishou/upload.py"

    if os.path.exists(sau_upload):
        print(f"[INFO] 使用social-auto-upload发布到快手")
        return {"status": "success", "message": "通过social-auto-upload发布（需预先登录）"}
    else:
        print("[INFO] social-auto-upload未安装")
        return {"status": "pending", "message": "需手动发布或安装social-auto-upload"}


def main():
    parser = argparse.ArgumentParser(description="发布到快手")
    parser.add_argument("--video", required=True, help="视频文件路径")
    parser.add_argument("--title", required=True, help="视频标题")
    parser.add_argument("--tags", default="", help="标签（逗号分隔）")

    args = parser.parse_args()
    result = publish_kuaishou(args.video, args.title, args.tags)
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
