#!/usr/bin/env python3
"""视频转录模块 - 提取字幕或使用ASR生成文案"""

import argparse
import json
import os
import sys
import subprocess

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)

from extract_audio import extract_audio


def extract_embedded_subtitles(video_path):
    """尝试提取视频内嵌字幕"""
    cmd = ["ffprobe", "-v", "quiet", "-print_format", "json",
           "-show_streams", "-select_streams", "s", video_path]

    try:
        result = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
        if result.returncode != 0:
            return None

        probe = json.loads(result.stdout)
        streams = probe.get("streams", [])

        if not streams:
            return None

        # 尝试提取第一个字幕流
        sub_cmd = [
            "ffmpeg", "-y", "-i", video_path,
            "-map", "0:s:0", "-f", "srt", "-"
        ]
        sub_result = subprocess.run(sub_cmd, capture_output=True, text=True, timeout=30)

        if sub_result.returncode == 0 and sub_result.stdout.strip():
            return parse_srt(sub_result.stdout)

    except Exception as e:
        print(f"[WARN] 提取内嵌字幕失败: {e}", file=sys.stderr)

    return None


def parse_srt(srt_content):
    """解析SRT字幕格式"""
    segments = []
    blocks = srt_content.strip().split("\n\n")

    for block in blocks:
        lines = block.strip().split("\n")
        if len(lines) < 3:
            continue

        try:
            time_line = lines[1]
            start_str, end_str = time_line.split(" --> ")
            start = parse_srt_time(start_str.strip())
            end = parse_srt_time(end_str.strip())
            text = " ".join(lines[2:]).strip()

            if text:
                segments.append({"start": round(start, 2), "end": round(end, 2), "text": text})
        except Exception:
            continue

    return segments


def parse_srt_time(time_str):
    """解析SRT时间格式 HH:MM:SS,mmm"""
    parts = time_str.replace(",", ".").split(":")
    h, m = int(parts[0]), int(parts[1])
    s = float(parts[2])
    return h * 3600 + m * 60 + s


def transcribe_with_whisper(audio_path, model_size="large-v3"):
    """使用faster-whisper转录"""
    try:
        from faster_whisper import WhisperModel
    except ImportError:
        print("[ERROR] faster-whisper未安装，请运行: pip install faster-whisper", file=sys.stderr)
        return None

    print(f"[INFO] 加载Whisper模型: {model_size}")
    model = WhisperModel(model_size, device="cpu", compute_type="int8")

    print(f"[INFO] 开始转录: {audio_path}")
    segments_iter, info = model.transcribe(audio_path, language="zh", beam_size=5)

    segments = []
    for seg in segments_iter:
        segments.append({
            "start": round(seg.start, 2),
            "end": round(seg.end, 2),
            "text": seg.text.strip(),
        })

    print(f"[INFO] 转录完成: {len(segments)} 个片段, 语言={info.language}")
    return segments


def transcribe_video(video_path, output_path, engine="whisper", model="large-v3"):
    """主转录入口"""
    video_id = os.path.basename(os.path.dirname(video_path))

    # 1. 尝试提取内嵌字幕
    print("[INFO] 尝试提取内嵌字幕...")
    segments = extract_embedded_subtitles(video_path)
    source = "embedded_subtitle"

    # 2. 若无内嵌字幕，使用ASR
    if not segments:
        print("[INFO] 无内嵌字幕，使用ASR转录...")
        audio_path = os.path.join(os.path.dirname(video_path), "audio.wav")

        if not extract_audio(video_path, audio_path):
            print("[ERROR] 音频提取失败", file=sys.stderr)
            return False

        if engine == "whisper":
            segments = transcribe_with_whisper(audio_path, model)
            source = f"whisper-{model}"
        else:
            print(f"[ERROR] 不支持的ASR引擎: {engine}", file=sys.stderr)
            return False

    if not segments:
        print("[ERROR] 转录结果为空", file=sys.stderr)
        return False

    # 3. 生成输出
    full_text = " ".join(s["text"] for s in segments)
    transcript = {
        "video_id": video_id,
        "source": source,
        "language": "zh",
        "segments": segments,
        "full_text": full_text,
    }

    os.makedirs(os.path.dirname(output_path), exist_ok=True)
    with open(output_path, "w", encoding="utf-8") as f:
        json.dump(transcript, f, ensure_ascii=False, indent=2)

    print(f"[INFO] 转录结果已保存: {output_path}")
    print(f"[INFO] 全文长度: {len(full_text)} 字, 片段数: {len(segments)}")
    return True


def main():
    parser = argparse.ArgumentParser(description="视频转录")
    parser.add_argument("--input", required=True, help="视频文件路径")
    parser.add_argument("--output", required=True, help="输出JSON路径")
    parser.add_argument("--engine", default="whisper", choices=["whisper"], help="ASR引擎")
    parser.add_argument("--model", default="large-v3", help="Whisper模型大小")

    args = parser.parse_args()
    success = transcribe_video(args.input, args.output, args.engine, args.model)
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
