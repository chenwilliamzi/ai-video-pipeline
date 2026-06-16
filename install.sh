#!/bin/bash
# 企业AI落地短视频自动化系统 - 一键安装脚本
# 使用方法：复制全部内容到终端运行，或保存为 install.sh 后 bash install.sh

set -e

echo "=========================================="
echo "  企业AI落地短视频自动化系统 - 一键安装"
echo "=========================================="

# 1. 创建项目目录
PROJECT_DIR="$HOME/ai-video-pipeline"
mkdir -p "$PROJECT_DIR"
cd "$PROJECT_DIR"
echo "[1/6] 项目目录: $PROJECT_DIR"

# 2. 创建子目录
mkdir -p config skills/video-collector skills/video-subtitle-extractor \
  skills/text-rewriter skills/scene-generator skills/video-creator \
  skills/auto-publisher skills/video-pipeline-orc \
  data/raw_videos data/processed data/output data/archive logs \
  scripts tools

echo "[2/6] 目录结构创建完成"

# 3. 创建配置文件
cat > config/keywords.json << 'KEYWORDS_EOF'
{
  "keywords": ["企业AI落地", "AI商业化", "AI转型", "AI应用案例", "大模型落地"],
  "platforms": ["bilibili"],
  "max_videos_per_keyword": 5,
  "min_views": 10000,
  "date_range_days": 7,
  "download_quality": "best[height<=720]",
  "output_dir": "./data/raw_videos"
}
KEYWORDS_EOF

cat > config/pipeline_config.json << 'PIPELINE_EOF'
{
  "pipeline_name": "企业AI落地短视频自动化",
  "version": "1.0.0",
  "collect": {"enabled": true, "keywords_file": "./config/keywords.json"},
  "extract": {"enabled": true, "asr_engine": "whisper", "whisper_model": "large-v3"},
  "rewrite": {"enabled": true, "style": "conversational", "llm_provider": "deepseek"},
  "scene_generate": {"enabled": true, "generate_images": true, "scenes_per_minute": 10},
  "video_generate": {"enabled": true, "video_model": "MiniMax-Hailuo-2.3", "resolution": "1080P", "segment_duration": 6, "tts_voice": "male-qn-qingse", "bgm_style": "tech corporate ambient", "aspect_ratio": "9:16"},
  "publish": {"enabled": true, "mode": "dry_run", "targets": ["douyin", "bilibili", "xiaohongshu", "kuaishou"]},
  "data_dir": "./data",
  "log_dir": "./logs"
}
PIPELINE_EOF

cat > config/publish_targets.json << 'PUBLISH_EOF'
{
  "targets": [
    {"platform": "douyin", "enabled": true, "max_duration": 300, "aspect_ratio": "9:16", "max_size_mb": 4000, "tags": ["AI落地", "企业AI", "人工智能"]},
    {"platform": "bilibili", "enabled": true, "max_duration": 600, "aspect_ratio": "16:9", "max_size_mb": 8000, "tags": ["AI落地", "企业AI", "大模型"]},
    {"platform": "xiaohongshu", "enabled": true, "max_duration": 300, "aspect_ratio": "9:16", "max_size_mb": 5000, "tags": ["AI落地", "企业AI"]},
    {"platform": "kuaishou", "enabled": true, "max_duration": 600, "aspect_ratio": "9:16", "max_size_mb": 4000, "tags": ["AI落地", "企业AI"]}
  ]
}
PUBLISH_EOF

cat > config/.env << 'ENV_EOF'
# DeepSeek（文案改写+分镜）- 必填！去 https://platform.deepseek.com/ 申请
DEEPSEEK_API_KEY=在这里填你的Key
DEEPSEEK_API_BASE=https://api.deepseek.com/v1
DEEPSEEK_MODEL=deepseek-chat

# MiniMax（视频/图片/TTS/音乐）- 必填！去 https://www.minimaxi.com/ 申请
MINIMAX_API_KEY=在这里填你的Key
MINIMAX_API_BASE=https://api.minimaxi.com/v1

# ASR配置
ASR_ENGINE=whisper
WHISPER_MODEL=large-v3
ENV_EOF

echo "[3/6] 配置文件创建完成"

# 4. 下载所有Python脚本（从GitHub Gist或直接写入）
echo "[4/6] 正在创建脚本文件..."

# --- video-collector/search_bilibili.py ---
cat > skills/video-collector/search_bilibili.py << 'PYEOF'
#!/usr/bin/env python3
"""B站视频搜索"""
import argparse, json, os, sys, time, urllib.request, urllib.parse, urllib.error
from datetime import datetime, timedelta

BILIBILI_SEARCH_URL = "https://api.bilibili.com/x/web-interface/search/type"

def search_bilibili(keyword, page=1, page_size=20):
    params = {"keyword": keyword, "page": page, "page_size": page_size, "search_type": "video", "order": "click"}
    url = f"{BILIBILI_SEARCH_URL}?{urllib.parse.urlencode(params)}"
    req = urllib.request.Request(url)
    req.add_header("User-Agent", "Mozilla/5.0")
    req.add_header("Referer", "https://www.bilibili.com")
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.loads(resp.read().decode("utf-8"))
    except Exception as e:
        print(f"[ERROR] 搜索失败: {e}", file=sys.stderr)
        return []
    if data.get("code") != 0:
        return []
    results = data.get("data", {}).get("result", [])
    videos = []
    for item in results:
        bvid = item.get("bvid", "")
        if not bvid: continue
        play = item.get("play", 0)
        if isinstance(play, str):
            play = int(play.replace(",","")) if play.replace(",","").isdigit() else 0
        videos.append({
            "video_id": bvid, "platform": "bilibili",
            "title": item.get("title","").replace('<em class="keyword">',"").replace("</em>",""),
            "author": item.get("author",""), "view_count": play,
            "duration_str": item.get("duration","0:00"),
            "url": f"https://www.bilibili.com/video/{bvid}",
        })
    return videos

def search_and_filter(keyword, max_results=10, min_views=0, date_range_days=None, max_pages=5):
    all_videos, page = [], 1
    while len(all_videos) < max_results and page <= max_pages:
        videos = search_bilibili(keyword, page=page, page_size=20)
        if not videos: break
        for v in videos:
            if min_views > 0 and v["view_count"] < min_views: continue
            if not any(ev["video_id"] == v["video_id"] for ev in all_videos):
                all_videos.append(v)
        page += 1
        time.sleep(1)
    return all_videos[:max_results]

def main():
    parser = argparse.ArgumentParser(description="搜索B站视频")
    parser.add_argument("--keyword", required=True)
    parser.add_argument("--max-results", type=int, default=10)
    parser.add_argument("--min-views", type=int, default=0)
    parser.add_argument("--output", default="./data/raw_videos")
    args = parser.parse_args()
    videos = search_and_filter(args.keyword, args.max_results, args.min_views)
    print(f"找到 {len(videos)} 个视频")
    os.makedirs(args.output, exist_ok=True)
    with open(os.path.join(args.output, f"search_{args.keyword}_{int(time.time())}.json"), "w", encoding="utf-8") as f:
        json.dump(videos, f, ensure_ascii=False, indent=2)
    for i, v in enumerate(videos, 1):
        print(f"  {i}. [{v['video_id']}] {v['title']} ({v['view_count']}播放)")

if __name__ == "__main__":
    main()
PYEOF

# --- video-collector/download.py ---
cat > skills/video-collector/download.py << 'PYEOF'
#!/usr/bin/env python3
"""视频下载 - 使用yt-dlp"""
import argparse, json, os, sys, subprocess
from datetime import datetime

def download_video(url, output_dir, quality="best[height<=720]"):
    print(f"[INFO] 获取视频信息: {url}")
    try:
        result = subprocess.run(["yt-dlp","--dump-json","--no-download",url], capture_output=True, text=True, timeout=30)
        info = json.loads(result.stdout)
        video_id = info.get("id", info.get("bvid", url.split("/")[-1].split("?")[0]))
    except: video_id = url.split("/")[-1].split("?")[0]
    video_dir = os.path.join(output_dir, video_id)
    os.makedirs(video_dir, exist_ok=True)
    if os.path.exists(os.path.join(video_dir, "video.mp4")) and os.path.getsize(os.path.join(video_dir, "video.mp4")) > 0:
        print(f"[INFO] 已存在: {video_id}")
        return video_dir
    print(f"[INFO] 下载: {video_id}")
    cmd = ["yt-dlp","-f",quality,"-o",os.path.join(video_dir,"video.%(ext)s"),
           "--write-thumbnail","--write-info-json","--no-playlist","--retries","3",url]
    try:
        subprocess.run(cmd, capture_output=True, text=True, timeout=300)
    except subprocess.TimeoutExpired:
        print(f"[ERROR] 下载超时", file=sys.stderr)
        return None
    for f in os.listdir(video_dir):
        if f.endswith(".mp4") and f != "video.mp4":
            os.rename(os.path.join(video_dir,f), os.path.join(video_dir,"video.mp4"))
        elif f.endswith(".info.json"):
            try:
                with open(os.path.join(video_dir,f),"r",encoding="utf-8") as fp: raw=json.load(fp)
                meta = {"video_id":video_id,"platform":"bilibili" if "bilibili" in url else "other",
                        "title":raw.get("title",""),"author":raw.get("uploader",""),
                        "view_count":raw.get("view_count",0),"duration":raw.get("duration",0),
                        "url":url,"downloaded_at":datetime.now().isoformat()}
                with open(os.path.join(video_dir,"metadata.json"),"w",encoding="utf-8") as fp: json.dump(meta,fp,ensure_ascii=False,indent=2)
                os.remove(os.path.join(video_dir,f))
            except: pass
    print(f"[INFO] 完成: {video_dir}")
    return video_dir

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", required=True)
    parser.add_argument("--output", default="./data/raw_videos")
    parser.add_argument("--quality", default="best[height<=720]")
    args = parser.parse_args()
    r = download_video(args.url, args.output, args.quality)
    sys.exit(0 if r else 1)

if __name__ == "__main__":
    main()
PYEOF

# --- video-collector/collect.py ---
cat > skills/video-collector/collect.py << 'PYEOF'
#!/usr/bin/env python3
"""一键收集"""
import argparse, json, os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from search_bilibili import search_and_filter
from download import download_video

def collect(config_path, output_dir):
    with open(config_path,"r",encoding="utf-8") as f: config=json.load(f)
    keywords = config.get("keywords", ["企业AI落地"])
    max_per = config.get("max_videos_per_keyword", 5)
    min_views = config.get("min_views", 10000)
    date_range = config.get("date_range_days", 7)
    quality = config.get("download_quality", "best[height<=720]")
    all_videos, downloaded = [], []
    for kw in keywords:
        print(f"\n搜索: {kw}")
        videos = search_and_filter(kw, max_per, min_views, date_range)
        all_videos.extend(videos)
        time.sleep(2)
    seen, unique = set(), []
    for v in all_videos:
        if v["video_id"] not in seen: seen.add(v["video_id"]); unique.append(v)
    print(f"\n找到 {len(unique)} 个不重复视频")
    for v in unique:
        try: r = download_video(v["url"], output_dir, quality); downloaded.append({"video_id":v["video_id"],"path":r,"status":"success" if r else "failed"})
        except Exception as e: downloaded.append({"video_id":v["video_id"],"status":"error","error":str(e)})
    ok = sum(1 for d in downloaded if d["status"]=="success")
    print(f"\n完成: {ok}/{len(unique)}")

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", default="./config/keywords.json")
    parser.add_argument("--output", default="./data/raw_videos")
    args = parser.parse_args()
    collect(args.config, args.output)

if __name__ == "__main__":
    main()
PYEOF

# --- video-subtitle-extractor/extract_audio.py ---
cat > skills/video-subtitle-extractor/extract_audio.py << 'PYEOF'
#!/usr/bin/env python3
"""提取音频"""
import argparse, os, subprocess, sys
def extract_audio(video_path, output_path, sample_rate=16000):
    os.makedirs(os.path.dirname(output_path) or ".", exist_ok=True)
    cmd = ["ffmpeg","-y","-i",video_path,"-vn","-acodec","pcm_s16le","-ar",str(sample_rate),"-ac","1",output_path]
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
    return r.returncode == 0

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    sys.exit(0 if extract_audio(args.input, args.output) else 1)

if __name__ == "__main__":
    main()
PYEOF

# --- video-subtitle-extractor/transcribe.py ---
cat > skills/video-subtitle-extractor/transcribe.py << 'PYEOF'
#!/usr/bin/env python3
"""视频转录"""
import argparse, json, os, sys, subprocess
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from extract_audio import extract_audio

def transcribe_video(video_path, output_path, engine="whisper", model="large-v3"):
    video_id = os.path.basename(os.path.dirname(video_path))
    print("[INFO] 尝试提取内嵌字幕...")
    segments = None
    try:
        r = subprocess.run(["ffprobe","-v","quiet","-print_format","json","-show_streams","-select_streams","s",video_path], capture_output=True, text=True, timeout=30)
        if json.loads(r.stdout).get("streams"):
            sr = subprocess.run(["ffmpeg","-y","-i",video_path,"-map","0:s:0","-f","srt","-"], capture_output=True, text=True, timeout=30)
            if sr.returncode == 0 and sr.stdout.strip():
                segments = [{"start":0,"end":0,"text":l.strip()} for l in sr.stdout.split("\n") if l.strip() and not l.strip().isdigit() and "-->" not in l]
                if segments: print(f"[INFO] 内嵌字幕: {len(segments)} 段")
    except: pass
    if not segments:
        print("[INFO] 使用Whisper ASR...")
        audio_path = os.path.join(os.path.dirname(video_path), "audio.wav")
        if not extract_audio(video_path, audio_path):
            print("[ERROR] 音频提取失败", file=sys.stderr); return False
        try:
            from faster_whisper import WhisperModel
            wm = WhisperModel(model, device="cpu", compute_type="int8")
            seg_iter, info = wm.transcribe(audio_path, language="zh", beam_size=5)
            segments = [{"start":round(s.start,2),"end":round(s.end,2),"text":s.text.strip()} for s in seg_iter]
            print(f"[INFO] 转录: {len(segments)} 段, 语言={info.language}")
        except ImportError:
            print("[ERROR] 请安装: pip install faster-whisper", file=sys.stderr); return False
    if not segments:
        print("[ERROR] 转录结果为空", file=sys.stderr); return False
    full_text = " ".join(s["text"] for s in segments)
    result = {"video_id":video_id,"source":"whisper" if segments else "embedded","language":"zh","segments":segments,"full_text":full_text}
    os.makedirs(os.path.dirname(output_path) or ".", exist_ok=True)
    with open(output_path,"w",encoding="utf-8") as f: json.dump(result,f,ensure_ascii=False,indent=2)
    print(f"[INFO] 保存: {output_path}, {len(full_text)} 字")
    return True

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--engine", default="whisper")
    parser.add_argument("--model", default="large-v3")
    args = parser.parse_args()
    sys.exit(0 if transcribe_video(args.input, args.output, args.engine, args.model) else 1)

if __name__ == "__main__":
    main()
PYEOF

# --- text-rewriter/llm_client.py ---
cat > skills/text-rewriter/llm_client.py << 'PYEOF'
#!/usr/bin/env python3
"""LLM API客户端"""
import json, os, urllib.request, urllib.error

class LLMClient:
    def __init__(self, api_key=None, api_base=None, model=None):
        self.api_key = api_key or os.environ.get("DEEPSEEK_API_KEY","")
        self.api_base = (api_base or os.environ.get("DEEPSEEK_API_BASE","https://api.deepseek.com/v1")).rstrip("/")
        self.model = model or os.environ.get("DEEPSEEK_MODEL","deepseek-chat")
        if not self.api_key: raise ValueError("未设置DEEPSEEK_API_KEY")
    def chat(self, messages, temperature=0.7, max_tokens=4096, response_format=None):
        url = f"{self.api_base}/chat/completions"
        payload = {"model":self.model,"messages":messages,"temperature":temperature,"max_tokens":max_tokens}
        if response_format: payload["response_format"] = response_format
        data = json.dumps(payload).encode("utf-8")
        req = urllib.request.Request(url, data=data, method="POST")
        req.add_header("Content-Type","application/json")
        req.add_header("Authorization",f"Bearer {self.api_key}")
        with urllib.request.urlopen(req, timeout=120) as resp:
            return json.loads(resp.read().decode("utf-8"))["choices"][0]["message"]["content"]
    def chat_json(self, messages, temperature=0.7):
        content = self.chat(messages, temperature=temperature, response_format={"type":"json_object"})
        try: return json.loads(content)
        except: import re; m = re.search(r'\{.*\}', content, re.DOTALL); return json.loads(m.group()) if m else {}
PYEOF

# --- text-rewriter/rewrite.py ---
cat > skills/text-rewriter/rewrite.py << 'PYEOF'
#!/usr/bin/env python3
"""AI文案改写"""
import argparse, json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from llm_client import LLMClient

STYLES = {
    "conversational": "改写为口语化、亲切自然的短视频文案。开头3秒有强钩子。输出JSON: {rewritten_text, title_suggestions:[3个标题], tags:[5个标签]}",
    "professional": "改写为专业、有深度的短视频文案。观点清晰论据充分。输出同格式JSON。",
    "storytelling": "改写为有悬念、故事感的短视频文案。结尾有反转。输出同格式JSON。",
    "provocative": "改写为立场明确、引发讨论的短视频文案。开头抛反直觉观点。输出同格式JSON。",
}

def rewrite_text(input_path, output_path, style="conversational", api_key=None):
    with open(input_path,"r",encoding="utf-8") as f: transcript=json.load(f)
    text = transcript.get("full_text","") or " ".join(s.get("text","") for s in transcript.get("segments",[]))
    if not text.strip(): return False
    print(f"[INFO] 原文{len(text)}字, 风格={style}")
    client = LLMClient(api_key=api_key)
    result = client.chat_json([
        {"role":"system","content":f"你是短视频文案专家。{STYLES.get(style,STYLES['conversational'])}"},
        {"role":"user","content":f"原始文案：\n{text}"}
    ], temperature=0.7)
    rewritten = {"video_id":transcript.get("video_id",""),"original_text":text,
        "rewritten_text":result.get("rewritten_text",""),"style":style,"model":client.model,
        "title_suggestions":result.get("title_suggestions",[]),"tags":result.get("tags",[]),
        "word_count":len(result.get("rewritten_text",""))}
    os.makedirs(os.path.dirname(output_path) or ".", exist_ok=True)
    with open(output_path,"w",encoding="utf-8") as f: json.dump(rewritten,f,ensure_ascii=False,indent=2)
    print(f"[INFO] 改写完成: {rewritten['word_count']}字")
    return True

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--style", default="conversational", choices=list(STYLES.keys()))
    parser.add_argument("--api-key", default=None)
    args = parser.parse_args()
    sys.exit(0 if rewrite_text(args.input, args.output, args.style, args.api_key) else 1)

if __name__ == "__main__":
    main()
PYEOF

# --- scene-generator/generate_scenes.py ---
cat > skills/scene-generator/generate_scenes.py << 'PYEOF'
#!/usr/bin/env python3
"""分镜生成"""
import argparse, json, os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "text-rewriter"))
from llm_client import LLMClient

SCENE_PROMPT = """你是短视频分镜设计师。将文案拆分为分镜。
原则：每镜3-8秒；动静结合；开头3秒强钩子；镜头运动只允许:slow_zoom_in,slow_zoom_out,pan_left,pan_right,static,tilt_up
输出JSON: {total_duration:秒, scenes:[{id:1,duration:5,narration:"旁白",visual_description:"中文画面描述",camera_movement:"镜头类型",image_prompt:"English prompt for AI image/video,cinematic,16:9"}]}"""

def generate_scenes(input_path, output_path, api_key=None, spm=10):
    with open(input_path,"r",encoding="utf-8") as f: data=json.load(f)
    text, vid = data.get("rewritten_text",""), data.get("video_id","")
    if not text.strip(): return False
    est_dur = max(len(text)/4, 15)
    n_scenes = max(int(est_dur/60*spm), 3)
    print(f"[INFO] {len(text)}字, 预计{est_dur:.0f}秒, {n_scenes}个分镜")
    client = LLMClient(api_key=api_key)
    result = client.chat_json([
        {"role":"system","content":SCENE_PROMPT},
        {"role":"user","content":f"拆分为约{n_scenes}个分镜：\n{text}"}
    ], temperature=0.6)
    for i, s in enumerate(result.get("scenes",[])):
        s["id"] = i+1
        if "image_prompt" not in s: s["image_prompt"] = f"Cinematic shot, {s.get('visual_description','')}, 16:9"
        if "camera_movement" not in s: s["camera_movement"] = "slow_zoom_in"
        if "duration" not in s: s["duration"] = 5
    scenes_data = {"video_id":vid,"total_duration":result.get("total_duration",int(est_dur)),"scenes":result.get("scenes",[])}
    os.makedirs(os.path.dirname(output_path) or ".", exist_ok=True)
    with open(output_path,"w",encoding="utf-8") as f: json.dump(scenes_data,f,ensure_ascii=False,indent=2)
    print(f"[INFO] {len(scenes_data['scenes'])}个分镜生成完成")
    return True

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--api-key", default=None)
    args = parser.parse_args()
    sys.exit(0 if generate_scenes(args.input, args.output, args.api_key) else 1)

if __name__ == "__main__":
    main()
PYEOF

# --- scene-generator/generate_scene_images.py ---
cat > skills/scene-generator/generate_scene_images.py << 'PYEOF'
#!/usr/bin/env python3
"""分镜图片生成"""
import argparse, json, os, sys, subprocess
MM_SCRIPTS = os.environ.get("MINIMAX_SCRIPTS_DIR","/root/.codebuddy/skills/skill_2052764137292271616/scripts")
def generate_scene_images(input_path, output_dir, api_key=None):
    with open(input_path,"r",encoding="utf-8") as f: data=json.load(f)
    scenes, ok = data.get("scenes",[]), 0
    os.makedirs(output_dir, exist_ok=True)
    env = os.environ.copy()
    if api_key: env["MINIMAX_API_KEY"] = api_key
    for scene in scenes:
        sid, prompt = scene.get("id",0), scene.get("image_prompt","")
        if not prompt: continue
        out = os.path.join(output_dir, f"scene_{sid:02d}.png")
        if os.path.exists(out) and os.path.getsize(out) > 0: scene["image_path"]=out; ok+=1; continue
        mm_img = os.path.join(MM_SCRIPTS,"minimax_image.py")
        if os.path.exists(mm_img):
            r = subprocess.run(["python3",mm_img,"--prompt",prompt,"--output",out,"--aspect-ratio","16:9"], env=env, capture_output=True, text=True, timeout=60)
            if r.returncode==0 and os.path.exists(out): scene["image_path"]=out; ok+=1
        else: print(f"[WARN] MiniMax图片脚本不存在: {mm_img}")
    with open(input_path,"w",encoding="utf-8") as f: json.dump(data,f,ensure_ascii=False,indent=2)
    print(f"[INFO] 分镜图片: {ok}/{len(scenes)}")
    return ok > 0

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True); parser.add_argument("--output", required=True)
    parser.add_argument("--api-key", default=None)
    args = parser.parse_args()
    sys.exit(0 if generate_scene_images(args.input, args.output, args.api_key) else 1)

if __name__ == "__main__":
    main()
PYEOF

# --- video-creator (4个脚本) ---
cat > skills/video-creator/create_video_segments.py << 'PYEOF'
#!/usr/bin/env python3
"""视频片段生成"""
import argparse, json, os, sys, subprocess, time
MM_SCRIPTS = os.environ.get("MINIMAX_SCRIPTS_DIR","/root/.codebuddy/skills/skill_2052764137292271616/scripts")
def create_video_segments(input_path, output_dir, api_key=None, model="T2V-01-Director"):
    with open(input_path,"r",encoding="utf-8") as f: data=json.load(f)
    scenes, ok = data.get("scenes",[]), 0
    os.makedirs(output_dir, exist_ok=True)
    env = os.environ.copy()
    if api_key: env["MINIMAX_API_KEY"] = api_key
    for scene in scenes:
        sid = scene.get("id",0); prompt = scene.get("image_prompt","")
        out = os.path.join(output_dir, f"segment_{sid:02d}.mp4")
        if os.path.exists(out) and os.path.getsize(out) > 0: ok+=1; continue
        mm_vid = os.path.join(MM_SCRIPTS,"minimax_video.py")
        if not os.path.exists(mm_vid): print(f"[ERROR] 无MiniMax视频脚本"); continue
        r = subprocess.run(["python3",mm_vid,"--prompt",f"{prompt}, {scene.get('camera_movement','')}","--output",out,"--model",model], env=env, capture_output=True, text=True, timeout=600)
        if r.returncode==0 and os.path.exists(out): ok+=1
        time.sleep(3)
    print(f"[INFO] 视频片段: {ok}/{len(scenes)}")
    return ok > 0
def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input",required=True); parser.add_argument("--output",required=True); parser.add_argument("--api-key",default=None)
    args = parser.parse_args(); sys.exit(0 if create_video_segments(args.input,args.output,args.api_key) else 1)
if __name__=="__main__": main()
PYEOF

cat > skills/video-creator/create_narration.py << 'PYEOF'
#!/usr/bin/env python3
"""旁白生成"""
import argparse, json, os, sys, subprocess
MM_SCRIPTS = os.environ.get("MINIMAX_SCRIPTS_DIR","/root/.codebuddy/skills/skill_2052764137292271616/scripts")
def create_narration(input_path, output_dir, api_key=None, voice="male-qn-qingse"):
    with open(input_path,"r",encoding="utf-8") as f: data=json.load(f)
    scenes, files = data.get("scenes",[]), []
    audio_dir = os.path.join(output_dir,"narration"); os.makedirs(audio_dir, exist_ok=True)
    env = os.environ.copy()
    if api_key: env["MINIMAX_API_KEY"] = api_key
    for scene in scenes:
        sid = scene.get("id",0); text = scene.get("narration","")
        if not text: continue
        out = os.path.join(audio_dir, f"narration_{sid:02d}.mp3")
        if os.path.exists(out) and os.path.getsize(out) > 0: files.append(out); continue
        mm_tts = os.path.join(MM_SCRIPTS,"minimax_tts.py")
        if not os.path.exists(mm_tts): continue
        subprocess.run(["python3",mm_tts,"--text",text,"--output",out,"--voice",voice], env=env, capture_output=True, text=True, timeout=60)
        if os.path.exists(out): files.append(out)
    if files:
        lst = os.path.join(audio_dir,"list.txt")
        with open(lst,"w") as f: [f.write(f"file '{p}'\n") for p in files]
        subprocess.run(["ffmpeg","-y","-f","concat","-safe","0","-i",lst,"-c","copy",os.path.join(output_dir,"narration.mp3")], capture_output=True, text=True, timeout=30)
    print(f"[INFO] 旁白: {len(files)}段")
    return len(files) > 0
def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input",required=True); parser.add_argument("--output",required=True); parser.add_argument("--api-key",default=None)
    args = parser.parse_args(); sys.exit(0 if create_narration(args.input,args.output,args.api_key) else 1)
if __name__=="__main__": main()
PYEOF

cat > skills/video-creator/create_bgm.py << 'PYEOF'
#!/usr/bin/env python3
"""BGM生成"""
import argparse, os, sys, subprocess
MM_SCRIPTS = os.environ.get("MINIMAX_SCRIPTS_DIR","/root/.codebuddy/skills/skill_2052764137292271616/scripts")
def create_bgm(output_path, style="tech corporate ambient", api_key=None):
    os.makedirs(os.path.dirname(output_path) or ".", exist_ok=True)
    if os.path.exists(output_path) and os.path.getsize(output_path) > 0: return True
    env = os.environ.copy()
    if api_key: env["MINIMAX_API_KEY"] = api_key
    mm_music = os.path.join(MM_SCRIPTS,"minimax_music.py")
    if not os.path.exists(mm_music): print(f"[ERROR] 无MiniMax音乐脚本"); return False
    r = subprocess.run(["python3",mm_music,"--prompt",style,"--output",output_path], env=env, capture_output=True, text=True, timeout=120)
    return r.returncode == 0 and os.path.exists(output_path)
def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--style",default="tech corporate ambient"); parser.add_argument("--output",required=True); parser.add_argument("--api-key",default=None)
    args = parser.parse_args(); sys.exit(0 if create_bgm(args.output,args.style,args.api_key) else 1)
if __name__=="__main__": main()
PYEOF

cat > skills/video-creator/compose_final.py << 'PYEOF'
#!/usr/bin/env python3
"""视频合成"""
import argparse, json, os, sys, subprocess

def compose_final_video(segments_dir, audio_dir, scenes_path, output_path, aspect_ratio="9:16"):
    with open(scenes_path,"r",encoding="utf-8") as f: scenes_data=json.load(f)
    scenes = scenes_data.get("scenes",[])
    # 扫描片段
    segs = sorted([os.path.join(segments_dir,f) for f in os.listdir(segments_dir) if f.endswith(".mp4") and f.startswith("segment_")])
    if not segs: print("[ERROR] 无视频片段",file=sys.stderr); return False
    os.makedirs(os.path.dirname(output_path) or ".", exist_ok=True)
    # 拼接
    concat_file = os.path.join(os.path.dirname(output_path),"concat.txt")
    with open(concat_file,"w") as f: [f.write(f"file '{p}'\n") for p in segs]
    concat_video = os.path.join(os.path.dirname(output_path),"_concat.mp4")
    vf = ["-vf","pad=ih*9/16:ih:(ow-iw)/2:0:black"] if aspect_ratio == "9:16" else []
    r = subprocess.run(["ffmpeg","-y","-f","concat","-safe","0","-i",concat_file,*vf,"-c:v","libx264","-c:a","aac","-movflags","+faststart",concat_video], capture_output=True, text=True, timeout=300)
    if r.returncode != 0: print(f"[ERROR] 拼接失败: {r.stderr[:200]}",file=sys.stderr); return False
    # 混音
    narr = os.path.join(audio_dir,"narration.mp3")
    bgm = os.path.join(audio_dir,"bgm.mp3")
    has_n, has_b = os.path.exists(narr), os.path.exists(bgm)
    if has_n or has_b:
        inputs = ["-i",concat_video]; filt = []; idx = 1
        if has_n: inputs.extend(["-i",narr]); filt.append(f"[{idx}:a]aresample=44100[narr];"); idx+=1
        if has_b: inputs.extend(["-stream_loop","-1","-i",bgm]); filt.append(f"[{idx}:a]aresample=44100,volume=0.3[bgm];"); idx+=1
        if has_n and has_b: filt.append("[narr][bgm]amix=inputs=2:duration=longest:dropout_transition=3[aout]"); amap=["-map","0:v","-map","[aout]"]
        elif has_n: filt.append("[narr]acopy[aout]"); amap=["-map","0:v","-map","[aout]"]
        else: filt.append("[bgm]acopy[aout]"); amap=["-map","0:v","-map","[aout]"]
        r2 = subprocess.run(["ffmpeg","-y",*inputs,"-filter_complex","".join(filt),*amap,"-c:v","copy","-c:a","aac","-shortest","-movflags","+faststart",output_path], capture_output=True, text=True, timeout=300)
        if r2.returncode != 0: import shutil; shutil.copy2(concat_video, output_path)
    else:
        import shutil; shutil.copy2(concat_video, output_path)
    # SRT字幕
    srt, t = [], 0.0
    for s in scenes:
        dur = s.get("duration",5); nar = s.get("narration","")
        if nar:
            h,m,sc,ms = int(t//3600),int((t%3600)//60),int(t%60),int((t%1)*1000)
            eh,em,esc,ems = int((t+dur)//3600),int(((t+dur)%3600)//60),int((t+dur)%60),int(((t+dur)%1)*1000)
            srt += [str(len(srt)//4+1),f"{h:02d}:{m:02d}:{sc:02d},{ms:03d} --> {eh:02d}:{em:02d}:{esc:02d},{ems:03d}",nar,""]
        t += dur
    with open(os.path.join(os.path.dirname(output_path),"subtitles.srt"),"w",encoding="utf-8") as f: f.write("\n".join(srt))
    for tmp in [concat_video, concat_file]:
        try: os.remove(tmp)
        except: pass
    sz = os.path.getsize(output_path)/(1024*1024)
    print(f"[OK] 视频生成: {output_path} ({sz:.1f}MB)")
    return True

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--segments",required=True); parser.add_argument("--audio",required=True)
    parser.add_argument("--scenes",required=True); parser.add_argument("--output",required=True)
    parser.add_argument("--aspect-ratio",default="9:16")
    args = parser.parse_args()
    sys.exit(0 if compose_final_video(args.segments,args.audio,args.scenes,args.output,args.aspect_ratio) else 1)
if __name__=="__main__": main()
PYEOF

# --- auto-publisher/publish.py ---
cat > skills/auto-publisher/publish.py << 'PYEOF'
#!/usr/bin/env python3
"""自动发布"""
import argparse, json, os, sys, subprocess, time
from datetime import datetime

def check_limits(video_path, config):
    r = subprocess.run(["ffprobe","-v","quiet","-print_format","json","-show_format",video_path], capture_output=True, text=True, timeout=30)
    if r.returncode != 0: return False, "无法获取视频信息"
    dur = float(json.loads(r.stdout).get("format",{}).get("duration",0))
    sz = os.path.getsize(video_path)/(1024*1024)
    if dur > config.get("max_duration",600): return False, f"时长{dur:.0f}秒超限"
    if sz > config.get("max_size_mb",4000): return False, f"大小{sz:.1f}MB超限"
    return True, f"{dur:.0f}秒,{sz:.1f}MB"

def publish_all(video_path, metadata_path, config_path, mode="dry_run"):
    with open(metadata_path,"r",encoding="utf-8") as f: meta=json.load(f)
    with open(config_path,"r",encoding="utf-8") as f: config=json.load(f)
    results = []
    for target in config.get("targets",[]):
        if not target.get("enabled"): continue
        platform = target["platform"]
        ok, msg = check_limits(video_path, target)
        if not ok: results.append({"platform":platform,"status":"failed","reason":msg}); continue
        if mode == "dry_run": results.append({"platform":platform,"status":"simulated"}); continue
        if mode == "review":
            print(f"[REVIEW] 发布到{platform}: {msg}"); results.append({"platform":platform,"status":"pending","message":"需人工确认"}); continue
        results.append({"platform":platform,"status":"pending","message":"需安装social-auto-upload并配置Cookie"})
    result = {"video_id":meta.get("video_id",""),"published_at":datetime.now().isoformat(),"results":results}
    rp = os.path.join(os.path.dirname(video_path),"publish_result.json")
    with open(rp,"w",encoding="utf-8") as f: json.dump(result,f,ensure_ascii=False,indent=2)
    print(f"[INFO] 发布结果: {[(r['platform'],r['status']) for r in results]}")

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--video",required=True); parser.add_argument("--metadata",required=True)
    parser.add_argument("--config",default="./config/publish_targets.json"); parser.add_argument("--mode",default="dry_run",choices=["auto","review","dry_run"])
    args = parser.parse_args()
    publish_all(args.video,args.metadata,args.config,args.mode)
if __name__=="__main__": main()
PYEOF

# --- video-pipeline-orc (3个脚本) ---
cat > skills/video-pipeline-orc/run_pipeline.py << 'PYEOF'
#!/usr/bin/env python3
"""流水线编排器"""
import argparse, json, os, subprocess, sys, traceback
from datetime import datetime

SKILLS = os.path.dirname(os.path.abspath(__file__)) + "/.."
STEPS = ["collect","extract","rewrite","scene_generate","video_generate","publish"]
SCRIPTS = {
    "collect":f"{SKILLS}/video-collector/collect.py",
    "extract":f"{SKILLS}/video-subtitle-extractor/transcribe.py",
    "rewrite":f"{SKILLS}/text-rewriter/rewrite.py",
    "scene_generate":f"{SKILLS}/scene-generator/generate_scenes.py",
    "scene_images":f"{SKILLS}/scene-generator/generate_scene_images.py",
    "video_generate":f"{SKILLS}/video-creator/create_video_segments.py",
    "narration":f"{SKILLS}/video-creator/create_narration.py",
    "bgm":f"{SKILLS}/video-creator/create_bgm.py",
    "compose":f"{SKILLS}/video-creator/compose_final.py",
    "publish":f"{SKILLS}/auto-publisher/publish.py",
}

def run_cmd(cmd, timeout=1800, label=""):
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    if r.returncode != 0: raise RuntimeError(f"{label}失败: {r.stderr[:300]}")

def load_env():
    env_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "config", ".env")
    if not os.path.exists(env_path): return
    with open(env_path) as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, _, v = line.partition("=")
                k, v = k.strip(), v.strip()
                if k and v and not v.startswith("your_") and k not in os.environ:
                    os.environ[k] = v

class Orchestrator:
    def __init__(self, config_path):
        with open(config_path) as f: self.config = json.load(f)
        self.data_dir = self.config.get("data_dir","./data")
        self.manifest_path = os.path.join(self.data_dir,"pipeline_manifest.json")
        self.run_id = f"run_{datetime.now().strftime('%Y%m%d_%H%M%S')}"
        load_env()

    def run(self, until=None, video_id=None):
        manifest = {"run_id":self.run_id,"created_at":datetime.now().isoformat(),"status":"running","config_path":self.config_path if hasattr(self,'config_path') else "","videos":[]}
        os.makedirs(self.data_dir, exist_ok=True)
        if self.config.get("collect",{}).get("enabled",True):
            print("\n[STEP] 收集视频...")
            try:
                run_cmd(["python3",SCRIPTS["collect"],"--config",self.config.get("collect",{}).get("keywords_file","./config/keywords.json"),"--output",os.path.join(self.data_dir,"raw_videos")],timeout=600,label="收集")
            except Exception as e: print(f"[ERROR] 收集失败: {e}")
            raw_dir = os.path.join(self.data_dir,"raw_videos")
            if os.path.exists(raw_dir):
                for d in os.listdir(raw_dir):
                    vd = os.path.join(raw_dir,d)
                    if os.path.isdir(vd) and os.path.exists(os.path.join(vd,"video.mp4")):
                        manifest["videos"].append({"video_id":d,"status":"pending","steps":{"collect":{"status":"done"}},"errors":[]})

        for ve in manifest["videos"]:
            vid = ve["video_id"]
            if video_id and vid != video_id: continue
            raw = os.path.join(self.data_dir,"raw_videos",vid)
            proc = os.path.join(self.data_dir,"processed",vid)
            out = os.path.join(self.data_dir,"output",vid)
            os.makedirs(proc,exist_ok=True); os.makedirs(out,exist_ok=True)
            for step in ["extract","rewrite","scene_generate","video_generate","publish"]:
                if until and step == until: ve["status"]="completed"; break
                print(f"\n[STEP] {step}...")
                try:
                    if step == "extract":
                        run_cmd(["python3",SCRIPTS["extract"],"--input",os.path.join(raw,"video.mp4"),"--output",os.path.join(raw,"transcript.json")])
                    elif step == "rewrite":
                        run_cmd(["python3",SCRIPTS["rewrite"],"--input",os.path.join(raw,"transcript.json"),"--output",os.path.join(proc,"rewritten.json"),"--style",self.config.get("rewrite",{}).get("style","conversational")])
                    elif step == "scene_generate":
                        run_cmd(["python3",SCRIPTS["scene_generate"],"--input",os.path.join(proc,"rewritten.json"),"--output",os.path.join(proc,"scenes.json")])
                        run_cmd(["python3",SCRIPTS["scene_images"],"--input",os.path.join(proc,"scenes.json"),"--output",proc],timeout=300,label="分镜图片")
                    elif step == "video_generate":
                        run_cmd(["python3",SCRIPTS["video_generate"],"--input",os.path.join(proc,"scenes.json"),"--output",os.path.join(out,"segments")],timeout=1800,label="视频片段")
                        run_cmd(["python3",SCRIPTS["narration"],"--input",os.path.join(proc,"scenes.json"),"--output",os.path.join(out,"audio")],timeout=300,label="旁白")
                        run_cmd(["python3",SCRIPTS["bgm"],"--style",self.config.get("video_generate",{}).get("bgm_style","tech corporate ambient"),"--output",os.path.join(out,"audio","bgm.mp3")],timeout=120,label="BGM")
                        run_cmd(["python3",SCRIPTS["compose"],"--segments",os.path.join(out,"segments"),"--audio",os.path.join(out,"audio"),"--scenes",os.path.join(proc,"scenes.json"),"--output",os.path.join(out,"final_video.mp4")],timeout=300,label="合成")
                    elif step == "publish":
                        run_cmd(["python3",SCRIPTS["publish"],"--video",os.path.join(out,"final_video.mp4"),"--metadata",os.path.join(proc,"rewritten.json"),"--mode",self.config.get("publish",{}).get("mode","dry_run")])
                    ve["steps"][step] = {"status":"done"}
                    print(f"[OK] {step} 完成")
                except Exception as e:
                    ve["steps"][step] = {"status":"error","error":str(e)}
                    ve["status"] = "error"; ve.setdefault("errors",[]).append({"step":step,"error":str(e)})
                    print(f"[ERROR] {step}: {e}"); break
            else:
                ve["status"] = "completed"

        with open(self.manifest_path,"w",encoding="utf-8") as f: json.dump(manifest,f,ensure_ascii=False,indent=2)
        ok = sum(1 for v in manifest["videos"] if v.get("status")=="completed")
        err = sum(1 for v in manifest["videos"] if v.get("status")=="error")
        print(f"\n{'='*50}\n  完成: {ok}成功, {err}失败\n{'='*50}")

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config",default="./config/pipeline_config.json")
    parser.add_argument("--until",default=None,choices=STEPS)
    parser.add_argument("--video-id",default=None)
    args = parser.parse_args()
    Orchestrator(args.config).run(until=args.until,video_id=args.video_id)

if __name__=="__main__": main()
PYEOF

cat > skills/video-pipeline-orc/check_status.py << 'PYEOF'
#!/usr/bin/env python3
"""查看流水线状态"""
import json, os
mp = os.path.join("data","pipeline_manifest.json")
if not os.path.exists(mp): print("尚无运行记录"); exit()
with open(mp) as f: m = json.load(f)
print(f"\n流水线: {m.get('run_id','?')}")
for v in m.get("videos",[]):
    s = v.get("status","?")
    icon = "✓" if s=="completed" else "✗" if s=="error" else "…"
    done = sum(1 for x in v.get("steps",{}).values() if x.get("status")=="done")
    print(f"  {icon} {v['video_id']}: {done}步 ({s})")
PYEOF

cat > skills/video-pipeline-orc/retry_failed.py << 'PYEOF'
#!/usr/bin/env python3
"""重试失败项"""
import json, os, subprocess, sys
mp = os.path.join("data","pipeline_manifest.json")
if not os.path.exists(mp): print("无运行记录"); sys.exit(1)
with open(mp) as f: m = json.load(f)
failed = [v for v in m.get("videos",[]) if v.get("status")=="error"]
if not failed: print("无失败项"); sys.exit(0)
for v in failed:
    for step, info in v.get("steps",{}).items():
        if info.get("status")=="error": info["status"]="pending"
    v["status"] = "pending"; v["errors"] = []
with open(mp,"w") as f: json.dump(m,f,ensure_ascii=False,indent=2)
subprocess.run(["python3","skills/video-pipeline-orc/run_pipeline.py","--config","config/pipeline_config.json"])
PYEOF

# --- scripts/run_pipeline.py ---
cat > scripts/run_pipeline.py << 'PYEOF'
#!/usr/bin/env python3
"""一键运行入口"""
import sys, os, subprocess
orc = os.path.join(os.path.dirname(os.path.abspath(__file__)),"..","skills","video-pipeline-orc","run_pipeline.py")
sys.exit(subprocess.run(["python3",orc] + sys.argv[1:]).returncode)
PYEOF

echo "[4/6] 所有脚本创建完成"

# 5. 安装Python依赖
echo "[5/6] 安装Python依赖..."
pip install yt-dlp requests pydantic python-dotenv loguru 2>/dev/null
pip install faster-whisper 2>/dev/null
echo "[5/6] 依赖安装完成（如失败请手动安装）"

# 6. 完成
echo ""
echo "=========================================="
echo "  ✅ 安装完成！"
echo "=========================================="
echo ""
echo "  项目目录: $PROJECT_DIR"
echo ""
echo "  下一步："
echo "  1. 编辑 config/.env 填入 API Key"
echo "  2. 运行: python scripts/run_pipeline.py"
echo ""
echo "  单独测试："
echo "  python skills/video-collector/search_bilibili.py --keyword '企业AI落地'"
echo ""
echo "=========================================="
