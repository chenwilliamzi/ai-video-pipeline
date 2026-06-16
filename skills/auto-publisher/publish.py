#!/usr/bin/env python3
"""自动发布主入口 - 将视频发布到多个平台"""

import argparse
import json
import os
import sys
import time
from datetime import datetime


def check_platform_limits(video_path, platform_config):
    """检查视频是否符合平台限制"""
    import subprocess

    # 获取视频时长
    cmd = ["ffprobe", "-v", "quiet", "-print_format", "json",
           "-show_format", "-show_streams", video_path]
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=30)

    if result.returncode != 0:
        return False, "无法获取视频信息"

    probe = json.loads(result.stdout)
    duration = float(probe.get("format", {}).get("duration", 0))
    size_mb = os.path.getsize(video_path) / (1024 * 1024)

    max_duration = platform_config.get("max_duration", 600)
    max_size_mb = platform_config.get("max_size_mb", 4000)

    if duration > max_duration:
        return False, f"视频时长{duration:.0f}秒超过平台限制{max_duration}秒"

    if size_mb > max_size_mb:
        return False, f"视频大小{size_mb:.1f}MB超过平台限制{max_size_mb}MB"

    return True, f"视频时长{duration:.0f}秒, 大小{size_mb:.1f}MB"


def publish_to_platform(platform, video_path, metadata, config, mode="review"):
    """发布到指定平台"""
    platform_config = next((p for p in config.get("targets", []) if p["platform"] == platform), None)
    if not platform_config or not platform_config.get("enabled"):
        return {"platform": platform, "status": "skipped", "reason": "平台未启用"}

    # 检查视频限制
    valid, msg = check_platform_limits(video_path, platform_config)
    if not valid:
        return {"platform": platform, "status": "failed", "reason": msg}

    # 模拟模式
    if mode == "dry_run":
        return {"platform": platform, "status": "simulated", "message": "模拟发布成功"}

    # 人工审核模式
    if mode == "review":
        print(f"\n{'='*50}")
        print(f"[REVIEW] 即将发布到 {platform}")
        print(f"  视频: {video_path}")
        print(f"  标题: {metadata.get('title_suggestions', ['无'])[0]}")
        print(f"  标签: {', '.join(platform_config.get('tags', []))}")
        print(f"{'='*50}")

        confirm = input("确认发布？(y/n): ").strip().lower()
        if confirm != "y":
            return {"platform": platform, "status": "cancelled", "reason": "用户取消"}

    # 实际发布 - 调用平台特定脚本
    script_map = {
        "douyin": "publish_douyin.py",
        "bilibili": "publish_bilibili.py",
        "xiaohongshu": "publish_xiaohongshu.py",
        "kuaishou": "publish_kuaishou.py",
    }

    script_name = script_map.get(platform)
    if not script_name:
        return {"platform": platform, "status": "failed", "reason": "不支持的平台"}

    script_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), script_name)

    # 如果平台脚本不存在，使用social-auto-upload
    if not os.path.exists(script_path):
        return publish_via_social_auto_upload(platform, video_path, metadata, platform_config)

    # 调用平台脚本
    import subprocess
    title = metadata.get("title_suggestions", ["短视频"])[0]
    tags = ",".join(platform_config.get("tags", []))

    cmd = [
        "python3", script_path,
        "--video", video_path,
        "--title", title,
        "--tags", tags,
    ]

    try:
        result = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
        if result.returncode == 0:
            return {"platform": platform, "status": "success", "output": result.stdout.strip()}
        else:
            return {"platform": platform, "status": "failed", "error": result.stderr[:200]}
    except Exception as e:
        return {"platform": platform, "status": "error", "error": str(e)}


def publish_via_social_auto_upload(platform, video_path, metadata, platform_config):
    """通过social-auto-upload发布"""
    sau_path = "/workspace/tools/social-auto-upload"

    if not os.path.exists(sau_path):
        return {
            "platform": platform,
            "status": "failed",
            "reason": "social-auto-upload未安装，请运行: git clone https://github.com/dreammis/social-auto-upload.git /workspace/tools/social-auto-upload"
        }

    title = metadata.get("title_suggestions", ["短视频"])[0]
    tags = " ".join([f"#{t}" for t in platform_config.get("tags", [])])

    # COUPLE-3修复：使用实际的目录结构
    platform_map = {
        "douyin": f"{sau_path}/uploader/douyin_uploader/main.py",
        "bilibili": f"{sau_path}/uploader/bilibili_uploader/runtime.py",
        "xiaohongshu": f"{sau_path}/uploader/xhs_uploader/main.py",
        "kuaishou": f"{sau_path}/skills/kuaishou-upload/scripts/examples/kuaishou_cli_template.py",
    }

    script_path = platform_map.get(platform)
    if not script_path or not os.path.exists(script_path):
        return {
            "platform": platform,
            "status": "failed",
            "reason": f"social-auto-upload中无{platform}可用上传脚本，需使用playwright浏览器自动化"
        }

    return {
        "platform": platform,
        "status": "pending",
        "message": f"需手动执行social-auto-upload上传: python3 {script_path}",
        "title": title,
        "tags": tags,
    }


def publish_all(video_path, metadata_path, config_path, mode="review"):
    """发布到所有配置的平台"""
    # 读取元数据
    with open(metadata_path, "r", encoding="utf-8") as f:
        metadata = json.load(f)

    # 读取发布配置
    with open(config_path, "r", encoding="utf-8") as f:
        config = json.load(f)

    results = []
    for target in config.get("targets", []):
        if not target.get("enabled"):
            continue

        platform = target["platform"]
        print(f"\n[INFO] 发布到 {platform}...")

        result = publish_to_platform(platform, video_path, metadata, config, mode)
        results.append(result)

        # 平台间间隔
        time.sleep(5)

    # 保存结果
    video_id = metadata.get("video_id", "unknown")
    publish_result = {
        "video_id": video_id,
        "published_at": datetime.now().isoformat(),
        "results": results,
    }

    result_path = os.path.join(os.path.dirname(video_path), "publish_result.json")
    with open(result_path, "w", encoding="utf-8") as f:
        json.dump(publish_result, f, ensure_ascii=False, indent=2)

    # 汇总
    success = sum(1 for r in results if r["status"] == "success")
    print(f"\n[RESULT] 发布完成: 成功{success}/{len(results)}")

    return publish_result


def main():
    parser = argparse.ArgumentParser(description="自动发布短视频")
    parser.add_argument("--video", required=True, help="视频文件路径")
    parser.add_argument("--metadata", required=True, help="改写文案JSON路径")
    parser.add_argument("--config", default="/workspace/config/publish_targets.json", help="发布配置路径")
    parser.add_argument("--mode", default="review", choices=["auto", "review", "dry_run"], help="发布模式")

    args = parser.parse_args()
    publish_all(args.video, args.metadata, args.config, args.mode)


if __name__ == "__main__":
    main()
