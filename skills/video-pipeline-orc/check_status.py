#!/usr/bin/env python3
"""查看流水线状态"""

import json
import os
import sys

DATA_DIR = "/workspace/data"
MANIFEST_PATH = os.path.join(DATA_DIR, "pipeline_manifest.json")

PIPELINE_STEPS = ["collect", "extract", "rewrite", "scene_generate", "video_generate", "publish"]
STEP_NAMES = {
    "collect": "收集视频",
    "extract": "提取文案",
    "rewrite": "改写文案",
    "scene_generate": "生成分镜",
    "video_generate": "生成视频",
    "publish": "自动发布",
}


def check_status():
    """查看流水线状态"""
    if not os.path.exists(MANIFEST_PATH):
        print("[INFO] 尚无流水线运行记录")
        print("[INFO] 运行流水线: python3 /root/.codebuddy/skills/video-pipeline-orc/scripts/run_pipeline.py")
        return

    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)

    print(f"\n{'='*70}")
    print(f"  流水线状态 - {manifest.get('run_id', 'N/A')}")
    print(f"  创建时间: {manifest.get('created_at', 'N/A')}")
    print(f"  整体状态: {manifest.get('status', 'N/A')}")
    print(f"{'='*70}")

    # 收集步骤状态
    collect = manifest.get("steps", {}).get("collect", {})
    print(f"\n  [收集] {collect.get('status', 'N/A')}")

    # 视频处理状态
    videos = manifest.get("videos", [])
    if not videos:
        print("\n  无视频数据")
        return

    for v in videos:
        vid = v.get("video_id", "unknown")
        status = v.get("status", "unknown")
        status_icon = "✓" if status == "completed" else "✗" if status == "error" else "…"

        print(f"\n  {status_icon} 视频: {vid} ({status})")

        for step in PIPELINE_STEPS:
            step_info = v.get("steps", {}).get(step, {})
            step_status = step_info.get("status", "pending")
            step_name = STEP_NAMES.get(step, step)

            icons = {"done": "✓", "in_progress": "→", "error": "✗", "pending": "·"}
            icon = icons.get(step_status, "?")

            line = f"    {icon} {step_name}: {step_status}"

            if step_status == "done" and step_info.get("completed_at"):
                line += f" ({step_info['completed_at'][:19]})"
            elif step_status == "error" and step_info.get("error"):
                line += f" - {step_info['error'][:80]}"

            print(line)

    # 汇总
    completed = sum(1 for v in videos if v.get("status") == "completed")
    errors = sum(1 for v in videos if v.get("status") == "error")
    print(f"\n  总计: {len(videos)} 个视频, 完成 {completed}, 失败 {errors}")
    print(f"{'='*70}")


if __name__ == "__main__":
    check_status()
