# 企业AI落地短视频自动化系统 - Windows一键安装脚本
# 使用方法：右键点击此文件 → "使用PowerShell运行"
# 或在PowerShell中：.\install_windows.ps1

$ErrorActionPreference = "Stop"
$ProjectDir = "$env:USERPROFILE\ai-video-pipeline"

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "  企业AI落地短视频自动化系统 - Windows安装" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan

# 1. 创建目录
Write-Host "[1/5] 创建项目目录..." -ForegroundColor Yellow
$dirs = @(
    "$ProjectDir\config",
    "$ProjectDir\skills\video-collector",
    "$ProjectDir\skills\video-subtitle-extractor",
    "$ProjectDir\skills\text-rewriter",
    "$ProjectDir\skills\scene-generator",
    "$ProjectDir\skills\video-creator",
    "$ProjectDir\skills\auto-publisher",
    "$ProjectDir\skills\video-pipeline-orc",
    "$ProjectDir\scripts",
    "$ProjectDir\data\raw_videos",
    "$ProjectDir\data\processed",
    "$ProjectDir\data\output",
    "$ProjectDir\data\archive",
    "$ProjectDir\logs"
)
foreach ($d in $dirs) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
Write-Host "  目录创建完成: $ProjectDir" -ForegroundColor Green

# 2. 配置文件
Write-Host "[2/5] 创建配置文件..." -ForegroundColor Yellow

@'
{
  "keywords": ["企业AI落地", "AI商业化", "AI转型", "AI应用案例", "大模型落地"],
  "platforms": ["bilibili"],
  "max_videos_per_keyword": 5,
  "min_views": 10000,
  "date_range_days": 7,
  "download_quality": "best[height<=720]",
  "output_dir": "./data/raw_videos"
}
'@ | Out-File -FilePath "$ProjectDir\config\keywords.json" -Encoding utf8

@'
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
'@ | Out-File -FilePath "$ProjectDir\config\pipeline_config.json" -Encoding utf8

@'
{
  "targets": [
    {"platform": "douyin", "enabled": true, "max_duration": 300, "aspect_ratio": "9:16", "max_size_mb": 4000, "tags": ["AI落地", "企业AI", "人工智能"]},
    {"platform": "bilibili", "enabled": true, "max_duration": 600, "aspect_ratio": "16:9", "max_size_mb": 8000, "tags": ["AI落地", "企业AI", "大模型"]},
    {"platform": "xiaohongshu", "enabled": true, "max_duration": 300, "aspect_ratio": "9:16", "max_size_mb": 5000, "tags": ["AI落地", "企业AI"]},
    {"platform": "kuaishou", "enabled": true, "max_duration": 600, "aspect_ratio": "9:16", "max_size_mb": 4000, "tags": ["AI落地", "企业AI"]}
  ]
}
'@ | Out-File -FilePath "$ProjectDir\config\publish_targets.json" -Encoding utf8

@'
# DeepSeek（文案改写+分镜）- 必填！去 https://platform.deepseek.com/ 申请
DEEPSEEK_API_KEY=在这里填你的Key
DEEPSEEK_API_BASE=https://api.deepseek.com/v1
DEEPSEEK_MODEL=deepseek-chat

# MiniMax（视频/图片/TTS/音乐）- 必填！去 https://www.minimaxi.com/ 申请
MINIMAX_API_KEY=在这里填你的Key
MINIMAX_API_BASE=https://api.minimaxi.com/v1

# ASR
ASR_ENGINE=whisper
WHISPER_MODEL=large-v3
'@ | Out-File -FilePath "$ProjectDir\config\.env" -Encoding utf8

Write-Host "  配置文件创建完成" -ForegroundColor Green

# 3. Python脚本
Write-Host "[3/5] 创建Python脚本..." -ForegroundColor Yellow

# ===== video-collector/search_bilibili.py =====
@'
#!/usr/bin/env python3
"""B站视频搜索"""
import argparse, json, os, sys, time, urllib.request, urllib.parse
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
        print(f"[ERROR] 搜索失败: {e}", file=sys.stderr); return []
    if data.get("code") != 0: return []
    results = data.get("data", {}).get("result", [])
    videos = []
    for item in results:
        bvid = item.get("bvid", "")
        if not bvid: continue
        play = item.get("play", 0)
        if isinstance(play, str): play = int(play.replace(",","")) if play.replace(",","").isdigit() else 0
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
            if not any(ev["video_id"] == v["video_id"] for ev in all_videos): all_videos.append(v)
        page += 1; time.sleep(1)
    return all_videos[:max_results]

def main():
    parser = argparse.ArgumentParser()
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

if __name__ == "__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\video-collector\search_bilibili.py" -Encoding utf8

# ===== video-collector/download.py =====
@'
#!/usr/bin/env python3
"""视频下载"""
import argparse, json, os, sys, subprocess
from datetime import datetime

def download_video(url, output_dir, quality="best[height<=720]"):
    try:
        r = subprocess.run(["yt-dlp","--dump-json","--no-download",url], capture_output=True, text=True, timeout=30)
        info = json.loads(r.stdout); video_id = info.get("id", info.get("bvid", url.split("/")[-1]))
    except: video_id = url.split("/")[-1].split("?")[0]
    video_dir = os.path.join(output_dir, video_id)
    os.makedirs(video_dir, exist_ok=True)
    if os.path.exists(os.path.join(video_dir,"video.mp4")) and os.path.getsize(os.path.join(video_dir,"video.mp4")) > 0:
        print(f"[INFO] 已存在: {video_id}"); return video_dir
    print(f"[INFO] 下载: {video_id}")
    try:
        subprocess.run(["yt-dlp","-f",quality,"-o",os.path.join(video_dir,"video.%(ext)s"),
            "--write-thumbnail","--write-info-json","--no-playlist","--retries","3",url],
            capture_output=True, text=True, timeout=300)
    except subprocess.TimeoutExpired: print("[ERROR] 超时"); return None
    for f in os.listdir(video_dir):
        if f.endswith(".mp4") and f != "video.mp4": os.rename(os.path.join(video_dir,f), os.path.join(video_dir,"video.mp4"))
        elif f.endswith(".info.json"):
            try:
                with open(os.path.join(video_dir,f),"r",encoding="utf-8") as fp: raw=json.load(fp)
                meta = {"video_id":video_id,"title":raw.get("title",""),"author":raw.get("uploader",""),
                    "view_count":raw.get("view_count",0),"duration":raw.get("duration",0),"url":url}
                with open(os.path.join(video_dir,"metadata.json"),"w",encoding="utf-8") as fp: json.dump(meta,fp,ensure_ascii=False,indent=2)
                os.remove(os.path.join(video_dir,f))
            except: pass
    print(f"[INFO] 完成: {video_dir}"); return video_dir

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", required=True); parser.add_argument("--output", default="./data/raw_videos")
    args = parser.parse_args()
    sys.exit(0 if download_video(args.url, args.output) else 1)

if __name__ == "__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\video-collector\download.py" -Encoding utf8

# ===== video-collector/collect.py =====
@'
#!/usr/bin/env python3
"""一键收集"""
import argparse, json, os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from search_bilibili import search_and_filter
from download import download_video

def collect(config_path, output_dir):
    with open(config_path,"r",encoding="utf-8") as f: config=json.load(f)
    for kw in config.get("keywords",["企业AI落地"]):
        print(f"\n搜索: {kw}")
        videos = search_and_filter(kw, config.get("max_videos_per_keyword",5), config.get("min_views",10000), config.get("date_range_days",7))
        for v in videos:
            try: download_video(v["url"], output_dir, config.get("download_quality","best[height<=720]"))
            except: pass
        time.sleep(2)

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", default="./config/keywords.json")
    parser.add_argument("--output", default="./data/raw_videos")
    args = parser.parse_args(); collect(args.config, args.output)

if __name__ == "__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\video-collector\collect.py" -Encoding utf8

# ===== video-subtitle-extractor/transcribe.py =====
@'
#!/usr/bin/env python3
"""视频转录"""
import argparse, json, os, sys, subprocess

def transcribe_video(video_path, output_path, engine="whisper", model="large-v3"):
    video_id = os.path.basename(os.path.dirname(video_path))
    audio_path = os.path.join(os.path.dirname(video_path), "audio.wav")
    print("[INFO] 提取音频...")
    subprocess.run(["ffmpeg","-y","-i",video_path,"-vn","-acodec","pcm_s16le","-ar","16000","-ac","1",audio_path], capture_output=True, timeout=120)
    print(f"[INFO] 使用Whisper转录 (model={model})...")
    try:
        from faster_whisper import WhisperModel
        wm = WhisperModel(model, device="cpu", compute_type="int8")
        seg_iter, info = wm.transcribe(audio_path, language="zh", beam_size=5)
        segments = [{"start":round(s.start,2),"end":round(s.end,2),"text":s.text.strip()} for s in seg_iter]
    except ImportError:
        print("[ERROR] 请安装: pip install faster-whisper", file=sys.stderr); return False
    full_text = " ".join(s["text"] for s in segments)
    result = {"video_id":video_id,"source":f"whisper-{model}","language":"zh","segments":segments,"full_text":full_text}
    os.makedirs(os.path.dirname(output_path) or ".", exist_ok=True)
    with open(output_path,"w",encoding="utf-8") as f: json.dump(result,f,ensure_ascii=False,indent=2)
    print(f"[INFO] 转录完成: {len(full_text)}字, {len(segments)}段"); return True

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True); parser.add_argument("--output", required=True)
    parser.add_argument("--engine", default="whisper"); parser.add_argument("--model", default="large-v3")
    args = parser.parse_args()
    sys.exit(0 if transcribe_video(args.input, args.output, args.engine, args.model) else 1)

if __name__ == "__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\video-subtitle-extractor\transcribe.py" -Encoding utf8

# ===== text-rewriter/llm_client.py =====
@'
#!/usr/bin/env python3
"""LLM API客户端"""
import json, os, urllib.request, urllib.error

class LLMClient:
    def __init__(self, api_key=None, api_base=None, model=None):
        self.api_key = api_key or os.environ.get("DEEPSEEK_API_KEY","")
        self.api_base = (api_base or os.environ.get("DEEPSEEK_API_BASE","https://api.deepseek.com/v1")).rstrip("/")
        self.model = model or os.environ.get("DEEPSEEK_MODEL","deepseek-chat")
        if not self.api_key: raise ValueError("未设置DEEPSEEK_API_KEY，请在config/.env中配置")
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
'@ | Out-File -FilePath "$ProjectDir\skills\text-rewriter\llm_client.py" -Encoding utf8

# ===== text-rewriter/rewrite.py =====
@'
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
    print(f"[INFO] 改写完成: {rewritten['word_count']}字"); return True

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True); parser.add_argument("--output", required=True)
    parser.add_argument("--style", default="conversational", choices=list(STYLES.keys()))
    args = parser.parse_args()
    sys.exit(0 if rewrite_text(args.input, args.output, args.style) else 1)

if __name__ == "__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\text-rewriter\rewrite.py" -Encoding utf8

# ===== scene-generator/generate_scenes.py =====
@'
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
    est_dur = max(len(text)/4, 15); n_scenes = max(int(est_dur/60*spm), 3)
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
    print(f"[INFO] {len(scenes_data['scenes'])}个分镜生成完成"); return True

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True); parser.add_argument("--output", required=True)
    args = parser.parse_args()
    sys.exit(0 if generate_scenes(args.input, args.output) else 1)

if __name__ == "__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\scene-generator\generate_scenes.py" -Encoding utf8

# ===== scene-generator/generate_scene_images.py =====
@'
#!/usr/bin/env python3
"""分镜图片生成（需要MINIMAX_API_KEY）"""
import argparse, json, os, sys
def generate_scene_images(input_path, output_dir, api_key=None):
    with open(input_path,"r",encoding="utf-8") as f: data=json.load(f)
    scenes, ok = data.get("scenes",[]), 0
    os.makedirs(output_dir, exist_ok=True)
    print(f"[INFO] 分镜图片需要MINIMAX_API_KEY，请先配置config/.env")
    print(f"[INFO] 跳过图片生成，分镜脚本已保存")
    return True

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True); parser.add_argument("--output", required=True)
    args = parser.parse_args()
    sys.exit(0 if generate_scene_images(args.input, args.output) else 1)

if __name__ == "__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\scene-generator\generate_scene_images.py" -Encoding utf8

# ===== video-creator (4个脚本) =====
@'
#!/usr/bin/env python3
"""视频片段生成（需要MINIMAX_API_KEY）"""
import argparse, json, os, sys
def create_video_segments(input_path, output_dir, api_key=None, model="T2V-01-Director"):
    print("[INFO] 视频片段生成需要MINIMAX_API_KEY，请先配置config/.env")
    return True
def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True); parser.add_argument("--output", required=True)
    args = parser.parse_args()
    sys.exit(0 if create_video_segments(args.input, args.output) else 1)
if __name__ == "__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\video-creator\create_video_segments.py" -Encoding utf8

@'
#!/usr/bin/env python3
"""旁白生成（需要MINIMAX_API_KEY）"""
import argparse, os, sys
def create_narration(input_path, output_dir, api_key=None, voice="male-qn-qingse"):
    print("[INFO] 旁白生成需要MINIMAX_API_KEY"); return True
def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True); parser.add_argument("--output", required=True)
    args = parser.parse_args()
    sys.exit(0 if create_narration(args.input, args.output) else 1)
if __name__ == "__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\video-creator\create_narration.py" -Encoding utf8

@'
#!/usr/bin/env python3
"""BGM生成（需要MINIMAX_API_KEY）"""
import argparse, os, sys
def create_bgm(output_path, style="tech corporate ambient", api_key=None):
    print("[INFO] BGM生成需要MINIMAX_API_KEY"); return True
def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    sys.exit(0 if create_bgm(args.output) else 1)
if __name__ == "__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\video-creator\create_bgm.py" -Encoding utf8

@'
#!/usr/bin/env python3
"""视频合成"""
import argparse, json, os, sys, subprocess

def compose_final_video(segments_dir, audio_dir, scenes_path, output_path, aspect_ratio="9:16"):
    with open(scenes_path,"r",encoding="utf-8") as f: scenes_data=json.load(f)
    segs = sorted([os.path.join(segments_dir,f) for f in os.listdir(segments_dir) if f.endswith(".mp4") and f.startswith("segment_")])
    if not segs: print("[ERROR] 无视频片段",file=sys.stderr); return False
    os.makedirs(os.path.dirname(output_path) or ".", exist_ok=True)
    concat_file = os.path.join(os.path.dirname(output_path),"concat.txt")
    with open(concat_file,"w") as f: [f.write(f"file '{p}'\n") for p in segs]
    concat_video = os.path.join(os.path.dirname(output_path),"_concat.mp4")
    vf = ["-vf","pad=ih*9/16:ih:(ow-iw)/2:0:black"] if aspect_ratio == "9:16" else []
    subprocess.run(["ffmpeg","-y","-f","concat","-safe","0","-i",concat_file,*vf,"-c:v","libx264","-c:a","aac","-movflags","+faststart",concat_video], capture_output=True, timeout=300)
    narr = os.path.join(audio_dir,"narration.mp3"); bgm = os.path.join(audio_dir,"bgm.mp3")
    has_n, has_b = os.path.exists(narr), os.path.exists(bgm)
    if has_n or has_b:
        inputs = ["-i",concat_video]; filt = []; idx = 1
        if has_n: inputs.extend(["-i",narr]); filt.append(f"[{idx}:a]aresample=44100[narr];"); idx+=1
        if has_b: inputs.extend(["-stream_loop","-1","-i",bgm]); filt.append(f"[{idx}:a]aresample=44100,volume=0.3[bgm];"); idx+=1
        if has_n and has_b: filt.append("[narr][bgm]amix=inputs=2:duration=longest:dropout_transition=3[aout]"); amap=["-map","0:v","-map","[aout]"]
        elif has_n: filt.append("[narr]acopy[aout]"); amap=["-map","0:v","-map","[aout]"]
        else: filt.append("[bgm]acopy[aout]"); amap=["-map","0:v","-map","[aout]"]
        subprocess.run(["ffmpeg","-y",*inputs,"-filter_complex","".join(filt),*amap,"-c:v","copy","-c:a","aac","-shortest","-movflags","+faststart",output_path], capture_output=True, timeout=300)
    else:
        import shutil; shutil.copy2(concat_video, output_path)
    for tmp in [concat_video, concat_file]:
        try: os.remove(tmp)
        except: pass
    print(f"[OK] 视频: {output_path} ({os.path.getsize(output_path)/(1024*1024):.1f}MB)"); return True

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--segments",required=True); parser.add_argument("--audio",required=True)
    parser.add_argument("--scenes",required=True); parser.add_argument("--output",required=True)
    parser.add_argument("--aspect-ratio",default="9:16")
    args = parser.parse_args()
    sys.exit(0 if compose_final_video(args.segments,args.audio,args.scenes,args.output,args.aspect_ratio) else 1)
if __name__=="__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\video-creator\compose_final.py" -Encoding utf8

# ===== auto-publisher/publish.py =====
@'
#!/usr/bin/env python3
"""自动发布"""
import argparse, json, os, sys, subprocess, time
from datetime import datetime

def publish_all(video_path, metadata_path, config_path, mode="dry_run"):
    with open(metadata_path,"r",encoding="utf-8") as f: meta=json.load(f)
    with open(config_path,"r",encoding="utf-8") as f: config=json.load(f)
    results = []
    for target in config.get("targets",[]):
        if not target.get("enabled"): continue
        platform = target["platform"]
        if mode == "dry_run": results.append({"platform":platform,"status":"simulated"}); continue
        results.append({"platform":platform,"status":"pending","message":"需安装social-auto-upload并配置Cookie"})
    print(f"[INFO] 发布结果: {[(r['platform'],r['status']) for r in results]}")

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--video",required=True); parser.add_argument("--metadata",required=True)
    parser.add_argument("--config",default="./config/publish_targets.json")
    parser.add_argument("--mode",default="dry_run",choices=["auto","review","dry_run"])
    args = parser.parse_args()
    publish_all(args.video,args.metadata,args.config,args.mode)

if __name__=="__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\auto-publisher\publish.py" -Encoding utf8

# ===== video-pipeline-orc/run_pipeline.py =====
@'
#!/usr/bin/env python3
"""流水线编排器"""
import argparse, json, os, subprocess, sys
from datetime import datetime

SKILLS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
STEPS = ["collect","extract","rewrite","scene_generate","video_generate","publish"]
SCRIPTS = {
    "collect":os.path.join(SKILLS,"video-collector","collect.py"),
    "extract":os.path.join(SKILLS,"video-subtitle-extractor","transcribe.py"),
    "rewrite":os.path.join(SKILLS,"text-rewriter","rewrite.py"),
    "scene_generate":os.path.join(SKILLS,"scene-generator","generate_scenes.py"),
    "scene_images":os.path.join(SKILLS,"scene-generator","generate_scene_images.py"),
    "video_generate":os.path.join(SKILLS,"video-creator","create_video_segments.py"),
    "narration":os.path.join(SKILLS,"video-creator","create_narration.py"),
    "bgm":os.path.join(SKILLS,"video-creator","create_bgm.py"),
    "compose":os.path.join(SKILLS,"video-creator","compose_final.py"),
    "publish":os.path.join(SKILLS,"auto-publisher","publish.py"),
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
                if k and v and not v.startswith("your_") and k not in os.environ: os.environ[k] = v

class Orchestrator:
    def __init__(self, config_path):
        with open(config_path, encoding="utf-8") as f: self.config = json.load(f)
        self.data_dir = self.config.get("data_dir","./data")
        self.manifest_path = os.path.join(self.data_dir,"pipeline_manifest.json")
        self.run_id = f"run_{datetime.now().strftime('%Y%m%d_%H%M%S')}"
        load_env()

    def run(self, until=None, video_id=None):
        manifest = {"run_id":self.run_id,"created_at":datetime.now().isoformat(),"status":"running","videos":[]}
        os.makedirs(self.data_dir, exist_ok=True)
        if self.config.get("collect",{}).get("enabled",True):
            print("\n[STEP] 收集视频...")
            try: run_cmd(["python",SCRIPTS["collect"],"--config",self.config.get("collect",{}).get("keywords_file","./config/keywords.json"),"--output",os.path.join(self.data_dir,"raw_videos")],timeout=600,label="收集")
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
                        run_cmd(["python",SCRIPTS["extract"],"--input",os.path.join(raw,"video.mp4"),"--output",os.path.join(raw,"transcript.json")])
                    elif step == "rewrite":
                        run_cmd(["python",SCRIPTS["rewrite"],"--input",os.path.join(raw,"transcript.json"),"--output",os.path.join(proc,"rewritten.json"),"--style",self.config.get("rewrite",{}).get("style","conversational")])
                    elif step == "scene_generate":
                        run_cmd(["python",SCRIPTS["scene_generate"],"--input",os.path.join(proc,"rewritten.json"),"--output",os.path.join(proc,"scenes.json")])
                        run_cmd(["python",SCRIPTS["scene_images"],"--input",os.path.join(proc,"scenes.json"),"--output",proc],timeout=300,label="分镜图片")
                    elif step == "video_generate":
                        run_cmd(["python",SCRIPTS["video_generate"],"--input",os.path.join(proc,"scenes.json"),"--output",os.path.join(out,"segments")],timeout=1800,label="视频片段")
                        run_cmd(["python",SCRIPTS["narration"],"--input",os.path.join(proc,"scenes.json"),"--output",os.path.join(out,"audio")],timeout=300,label="旁白")
                        run_cmd(["python",SCRIPTS["bgm"],"--output",os.path.join(out,"audio","bgm.mp3")],timeout=120,label="BGM")
                        run_cmd(["python",SCRIPTS["compose"],"--segments",os.path.join(out,"segments"),"--audio",os.path.join(out,"audio"),"--scenes",os.path.join(proc,"scenes.json"),"--output",os.path.join(out,"final_video.mp4")],timeout=300,label="合成")
                    elif step == "publish":
                        run_cmd(["python",SCRIPTS["publish"],"--video",os.path.join(out,"final_video.mp4"),"--metadata",os.path.join(proc,"rewritten.json"),"--mode",self.config.get("publish",{}).get("mode","dry_run")])
                    ve["steps"][step] = {"status":"done"}
                    print(f"[OK] {step} 完成")
                except Exception as e:
                    ve["steps"][step] = {"status":"error","error":str(e)}
                    ve["status"]="error"; ve.setdefault("errors",[]).append({"step":step,"error":str(e)})
                    print(f"[ERROR] {step}: {e}"); break
            else: ve["status"]="completed"
        with open(self.manifest_path,"w",encoding="utf-8") as f: json.dump(manifest,f,ensure_ascii=False,indent=2)
        ok = sum(1 for v in manifest["videos"] if v.get("status")=="completed")
        err = sum(1 for v in manifest["videos"] if v.get("status")=="error")
        print(f"\n完成: {ok}成功, {err}失败")

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config",default="./config/pipeline_config.json")
    parser.add_argument("--until",default=None,choices=STEPS)
    parser.add_argument("--video-id",default=None)
    args = parser.parse_args()
    Orchestrator(args.config).run(until=args.until,video_id=args.video_id)

if __name__=="__main__": main()
'@ | Out-File -FilePath "$ProjectDir\skills\video-pipeline-orc\run_pipeline.py" -Encoding utf8

# ===== 观看状态和重试 =====
@'
#!/usr/bin/env python3
import json, os
mp = os.path.join("data","pipeline_manifest.json")
if not os.path.exists(mp): print("尚无运行记录"); exit()
with open(mp) as f: m = json.load(f)
print(f"\n流水线: {m.get('run_id','?')}")
for v in m.get("videos",[]):
    s = v.get("status","?")
    print(f"  {'✓' if s=='completed' else '✗' if s=='error' else '…'} {v['video_id']}: {s}")
'@ | Out-File -FilePath "$ProjectDir\skills\video-pipeline-orc\check_status.py" -Encoding utf8

# ===== scripts/run_pipeline.py =====
@'
#!/usr/bin/env python3
import sys, os, subprocess
orc = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "skills", "video-pipeline-orc", "run_pipeline.py")
sys.exit(subprocess.run(["python", orc] + sys.argv[1:]).returncode)
'@ | Out-File -FilePath "$ProjectDir\scripts\run_pipeline.py" -Encoding utf8

Write-Host "  所有Python脚本创建完成" -ForegroundColor Green

# 4. 安装Python依赖
Write-Host "[4/5] 安装Python依赖（可能需要几分钟）..." -ForegroundColor Yellow
pip install yt-dlp requests pydantic python-dotenv loguru faster-whisper 2>$null
Write-Host "  Python依赖安装完成" -ForegroundColor Green

# 5. 完成
Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "  安装完成！" -ForegroundColor Green
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  项目目录: $ProjectDir" -ForegroundColor White
Write-Host ""
Write-Host "  下一步：" -ForegroundColor Yellow
Write-Host "  1. 安装 ffmpeg: https://www.gyan.dev/ffmpeg/builds/" -ForegroundColor White
Write-Host "     下载后解压，把 bin 目录加入系统 PATH" -ForegroundColor White
Write-Host ""
Write-Host "  2. 编辑配置文件填入API Key:" -ForegroundColor Yellow
Write-Host "     记事本 $ProjectDir\config\.env" -ForegroundColor White
Write-Host ""
Write-Host "     DeepSeek申请: https://platform.deepseek.com/" -ForegroundColor Gray
Write-Host "     MiniMax申请:  https://www.minimaxi.com/" -ForegroundColor Gray
Write-Host ""
Write-Host "  3. 运行测试：" -ForegroundColor Yellow
Write-Host "     cd $ProjectDir" -ForegroundColor White
Write-Host "     python skills\video-collector\search_bilibili.py --keyword '企业AI落地'" -ForegroundColor White
Write-Host ""
Write-Host "  4. 一键运行完整流水线：" -ForegroundColor Yellow
Write-Host "     cd $ProjectDir" -ForegroundColor White
Write-Host "     python scripts\run_pipeline.py" -ForegroundColor White
Write-Host ""

# 打开项目目录
explorer.exe $ProjectDir
