#!/usr/bin/env python3
"""短视频自动化流水线主编排脚本 - 状态机驱动的端到端流程"""

import argparse
import json
import os
import subprocess
import sys
import traceback
from datetime import datetime

# Skill脚本路径 - 全部指向 /workspace/skills/
SKILLS_BASE = "/workspace/skills"
PIPELINE_STEPS = ["collect", "extract", "rewrite", "scene_generate", "video_generate", "publish"]

STEP_SCRIPTS = {
    "collect": f"{SKILLS_BASE}/video-collector/collect.py",
    "extract": f"{SKILLS_BASE}/video-subtitle-extractor/transcribe.py",
    "rewrite": f"{SKILLS_BASE}/text-rewriter/rewrite.py",
    "scene_generate": f"{SKILLS_BASE}/scene-generator/generate_scenes.py",
    "scene_images": f"{SKILLS_BASE}/scene-generator/generate_scene_images.py",
    "video_generate": f"{SKILLS_BASE}/video-creator/create_video_segments.py",
    "narration": f"{SKILLS_BASE}/video-creator/create_narration.py",
    "bgm": f"{SKILLS_BASE}/video-creator/create_bgm.py",
    "compose": f"{SKILLS_BASE}/video-creator/compose_final.py",
    "publish": f"{SKILLS_BASE}/auto-publisher/publish.py",
}


def _run_cmd(cmd, timeout=1800, label=""):
    """执行子进程命令，失败时抛异常"""
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    if result.returncode != 0:
        raise RuntimeError(f"{label}失败: {result.stderr[:300]}")
    return result


class PipelineOrchestrator:
    """流水线编排器"""

    def __init__(self, config_path):
        self.config_path = config_path
        with open(config_path, "r", encoding="utf-8") as f:
            self.config = json.load(f)

        self.data_dir = self.config.get("data_dir", "/workspace/data")
        self.manifest_path = os.path.join(self.data_dir, "pipeline_manifest.json")
        self.run_id = f"run_{datetime.now().strftime('%Y%m%d_%H%M%S')}"
        self._load_env()

    def _load_env(self):
        """加载.env环境变量"""
        env_path = "/workspace/config/.env"
        if not os.path.exists(env_path):
            return
        with open(env_path, "r") as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    key, _, value = line.partition("=")
                    key, value = key.strip(), value.strip()
                    if key and value and value != f"your_{key.lower()}_here" and key not in os.environ:
                        os.environ[key] = value

    def _init_manifest(self):
        manifest = {
            "run_id": self.run_id,
            "created_at": datetime.now().isoformat(),
            "status": "running",
            "config_path": self.config_path,
            "videos": [],
        }
        os.makedirs(self.data_dir, exist_ok=True)
        with open(self.manifest_path, "w", encoding="utf-8") as f:
            json.dump(manifest, f, ensure_ascii=False, indent=2)
        return manifest

    def _load_manifest(self):
        if os.path.exists(self.manifest_path):
            with open(self.manifest_path, "r", encoding="utf-8") as f:
                return json.load(f)
        return self._init_manifest()

    def _save_manifest(self, manifest):
        with open(self.manifest_path, "w", encoding="utf-8") as f:
            json.dump(manifest, f, ensure_ascii=False, indent=2)

    def run(self, until=None, video_id=None):
        manifest = self._load_manifest()
        if manifest.get("run_id") != self.run_id:
            manifest = self._init_manifest()

        print(f"\n{'='*60}")
        print(f"  短视频自动化流水线 - {self.run_id}")
        print(f"{'='*60}")

        # 收集
        if self.config.get("collect", {}).get("enabled", True):
            self._run_collect(manifest)

        # 逐视频处理
        for ve in manifest.get("videos", []):
            vid = ve["video_id"]
            if video_id and vid != video_id:
                continue
            if ve.get("status") == "completed":
                print(f"\n[INFO] {vid} 已完成，跳过")
                continue
            if ve.get("status") == "error" and not video_id:
                print(f"\n[INFO] {vid} 有错误，跳过（--video-id 重试）")
                continue

            print(f"\n{'='*40}\n  处理: {vid}\n{'='*40}")

            for step in ["extract", "rewrite", "scene_generate", "video_generate", "publish"]:
                if until and step == until:
                    ve["status"] = "completed"
                    self._save_manifest(manifest)
                    print(f"[INFO] 运行到 {step} 为止")
                    break

                if not self._step_enabled(step):
                    continue

                if ve.get("steps", {}).get(step, {}).get("status") == "done":
                    print(f"[INFO] [{step}] 已完成，跳过")
                    continue

                ve["status"] = step
                self._save_manifest(manifest)

                ok = self._run_step(step, vid, ve, manifest)
                if not ok:
                    ve["status"] = "error"
                    self._save_manifest(manifest)
                    break

                if step == "publish" or (until and step == until):
                    ve["status"] = "completed"

            self._save_manifest(manifest)

        all_done = all(v.get("status") in ("completed", "error") for v in manifest.get("videos", []))
        manifest["status"] = "completed" if all_done else "partial"
        self._save_manifest(manifest)
        self._print_summary(manifest)
        return manifest

    def _step_enabled(self, step):
        cfg = self.config.get(step, {})
        if isinstance(cfg, dict) and not cfg.get("enabled", True):
            print(f"[INFO] [{step}] 已禁用，跳过")
            return False
        return True

    def _run_collect(self, manifest):
        print(f"\n[STEP] 收集视频...")
        keywords_file = self.config.get("collect", {}).get("keywords_file", "/workspace/config/keywords.json")
        output_dir = os.path.join(self.data_dir, "raw_videos")

        _run_cmd(["python3", STEP_SCRIPTS["collect"], "--config", keywords_file, "--output", output_dir],
                 timeout=600, label="收集")

        for d in os.listdir(output_dir):
            vdir = os.path.join(output_dir, d)
            if os.path.isdir(vdir) and os.path.exists(os.path.join(vdir, "video.mp4")):
                if not any(v["video_id"] == d for v in manifest.get("videos", [])):
                    manifest.setdefault("videos", []).append({
                        "video_id": d, "status": "pending",
                        "steps": {"collect": {"status": "done", "completed_at": datetime.now().isoformat()}},
                        "errors": [],
                    })
        self._save_manifest(manifest)

    def _run_step(self, step, vid, ve, manifest):
        """运行单个步骤"""
        names = {"extract": "提取文案", "rewrite": "改写文案", "scene_generate": "生成分镜",
                 "video_generate": "生成视频", "publish": "自动发布"}
        print(f"\n[STEP] {names.get(step, step)}...")

        ve.setdefault("steps", {}).setdefault(step, {})
        ve["steps"][step] = {"status": "in_progress", "started_at": datetime.now().isoformat()}
        self._save_manifest(manifest)

        raw = os.path.join(self.data_dir, "raw_videos", vid)
        proc = os.path.join(self.data_dir, "processed", vid)
        out = os.path.join(self.data_dir, "output", vid)
        os.makedirs(proc, exist_ok=True)
        os.makedirs(out, exist_ok=True)

        try:
            if step == "extract":
                _run_cmd(["python3", STEP_SCRIPTS["extract"],
                          "--input", os.path.join(raw, "video.mp4"),
                          "--output", os.path.join(raw, "transcript.json"),
                          "--engine", self.config.get("extract", {}).get("asr_engine", "whisper")])

            elif step == "rewrite":
                _run_cmd(["python3", STEP_SCRIPTS["rewrite"],
                          "--input", os.path.join(raw, "transcript.json"),
                          "--output", os.path.join(proc, "rewritten.json"),
                          "--style", self.config.get("rewrite", {}).get("style", "conversational")])

            elif step == "scene_generate":
                # 生成分镜脚本
                _run_cmd(["python3", STEP_SCRIPTS["scene_generate"],
                          "--input", os.path.join(proc, "rewritten.json"),
                          "--output", os.path.join(proc, "scenes.json")])
                # 生成分镜图片（BUG-2修复：补上漏掉的调用）
                _run_cmd(["python3", STEP_SCRIPTS["scene_images"],
                          "--input", os.path.join(proc, "scenes.json"),
                          "--output", proc], timeout=300, label="分镜图片")

            elif step == "video_generate":
                scenes_file = os.path.join(proc, "scenes.json")
                seg_dir = os.path.join(out, "segments")
                audio_dir = os.path.join(out, "audio")

                # 视频片段
                _run_cmd(["python3", STEP_SCRIPTS["video_generate"],
                          "--input", scenes_file, "--output", seg_dir], timeout=1800, label="视频片段")

                # 旁白（BUG-3修复：检查返回码）
                _run_cmd(["python3", STEP_SCRIPTS["narration"],
                          "--input", scenes_file, "--output", audio_dir,
                          "--voice", self.config.get("video_generate", {}).get("tts_voice", "male-qn-qingse")],
                         timeout=300, label="旁白")

                # BGM
                _run_cmd(["python3", STEP_SCRIPTS["bgm"],
                          "--style", self.config.get("video_generate", {}).get("bgm_style", "tech corporate ambient"),
                          "--output", os.path.join(audio_dir, "bgm.mp3")],
                         timeout=120, label="BGM")

                # 合成
                _run_cmd(["python3", STEP_SCRIPTS["compose"],
                          "--segments", seg_dir, "--audio", audio_dir,
                          "--scenes", scenes_file,
                          "--output", os.path.join(out, "final_video.mp4"),
                          "--aspect-ratio", self.config.get("video_generate", {}).get("aspect_ratio", "9:16")],
                         timeout=300, label="合成")

                ve["steps"][step]["output"] = os.path.join(out, "final_video.mp4")

            elif step == "publish":
                # BUG-4修复：编排器调用时用dry_run避免input()崩溃
                mode = self.config.get("publish", {}).get("mode", "dry_run")
                _run_cmd(["python3", STEP_SCRIPTS["publish"],
                          "--video", os.path.join(out, "final_video.mp4"),
                          "--metadata", os.path.join(proc, "rewritten.json"),
                          "--config", "/workspace/config/publish_targets.json",
                          "--mode", mode],
                         timeout=300, label="发布")

            ve["steps"][step]["status"] = "done"
            ve["steps"][step]["completed_at"] = datetime.now().isoformat()
            self._save_manifest(manifest)
            print(f"[OK] {names.get(step, step)} 完成")
            return True

        except Exception as e:
            ve["steps"][step]["status"] = "error"
            ve["steps"][step]["error"] = str(e)
            ve.setdefault("errors", []).append({"step": step, "error": str(e)})
            self._save_manifest(manifest)
            print(f"[ERROR] {names.get(step, step)} 失败: {e}")
            traceback.print_exc()
            return False

    def _print_summary(self, manifest):
        videos = manifest.get("videos", [])
        print(f"\n{'='*60}")
        print(f"  汇总 - {manifest['run_id']}")
        print(f"{'='*60}")
        for v in videos:
            s = v.get("status", "?")
            icon = "✓" if s == "completed" else "✗" if s == "error" else "…"
            done = sum(1 for x in v.get("steps", {}).values() if x.get("status") == "done")
            print(f"  {icon} {v['video_id']}: {done}/{len(PIPELINE_STEPS)} ({s})")
        c = sum(1 for v in videos if v.get("status") == "completed")
        e = sum(1 for v in videos if v.get("status") == "error")
        print(f"\n  总计: {len(videos)}, 成功 {c}, 失败 {e}")
        print(f"{'='*60}")


def main():
    parser = argparse.ArgumentParser(description="短视频自动化流水线")
    parser.add_argument("--config", default="/workspace/config/pipeline_config.json")
    parser.add_argument("--until", default=None, choices=PIPELINE_STEPS)
    parser.add_argument("--video-id", default=None)
    args = parser.parse_args()
    PipelineOrchestrator(args.config).run(until=args.until, video_id=args.video_id)


if __name__ == "__main__":
    main()
