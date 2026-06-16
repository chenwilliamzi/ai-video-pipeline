#!/usr/bin/env python3
"""重试流水线中失败的步骤"""

import argparse
import json
import os
import sys
import subprocess

MANIFEST_PATH = "/workspace/data/pipeline_manifest.json"

# 主编排脚本路径
RUN_PIPELINE = "/root/.codebuddy/skills/video-pipeline-orc/scripts/run_pipeline.py"


def retry_failed(run_id=None):
    """重试失败的视频"""
    if not os.path.exists(MANIFEST_PATH):
        print("[ERROR] 无流水线运行记录", file=sys.stderr)
        return

    with open(MANIFEST_PATH, "r", encoding="utf-8") as f:
        manifest = json.load(f)

    if run_id and manifest.get("run_id") != run_id:
        print(f"[ERROR] 未找到run_id: {run_id}", file=sys.stderr)
        return

    failed_videos = [v for v in manifest.get("videos", []) if v.get("status") == "error"]

    if not failed_videos:
        print("[INFO] 无失败的视频需要重试")
        return

    print(f"[INFO] 找到 {len(failed_videos)} 个失败的视频")

    for v in failed_videos:
        vid = v["video_id"]
        error_steps = [step for step, info in v.get("steps", {}).items() if info.get("status") == "error"]

        print(f"\n[INFO] 重试视频 {vid}，失败步骤: {', '.join(error_steps)}")

        # 将失败步骤状态重置为pending
        for step in error_steps:
            v["steps"][step]["status"] = "pending"
            v["steps"][step].pop("error", None)

        v["status"] = "pending"
        v["errors"] = []

    # 保存更新后的manifest
    with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)

    # 重新运行流水线
    print("\n[INFO] 重新运行流水线...")
    # BUG-9修复：使用正确的默认配置路径
    config_path = manifest.get("config_path", "/workspace/config/pipeline_config.json")

    cmd = ["python3", RUN_PIPELINE, "--config", config_path]
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=3600)

    print(result.stdout)
    if result.stderr:
        print(result.stderr, file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description="重试失败的视频")
    parser.add_argument("--run-id", default=None, help="指定run_id")

    args = parser.parse_args()
    retry_failed(args.run_id)


if __name__ == "__main__":
    main()
