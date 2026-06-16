# 企业AI落地短视频自动化系统 - 本地部署指南

## 前提条件

你的电脑需要：
- **操作系统**：Windows 10+ / macOS / Linux
- **Python**：3.10+
- **ffmpeg**：用于音视频处理
- **约2GB磁盘空间**：用于模型和依赖

---

## 第一步：下载项目

将 `ai-video-pipeline.tar.gz` 下载到本地，然后解压：

```bash
# Linux/macOS
mkdir ai-video-pipeline
cd ai-video-pipeline
tar xzf ai-video-pipeline.tar.gz

# Windows - 用 7-Zip 或 WinRAR 解压
```

解压后目录结构：
```
ai-video-pipeline/
├── config/              ← 配置文件
├── skills/             ← 所有Python脚本
├── scripts/            ← 一键运行入口
├── tools/              ← social-auto-upload发布工具
└── README.md
```

---

## 第二步：安装 Python 依赖

```bash
# 创建虚拟环境（推荐）
python -m venv venv

# 激活虚拟环境
# Linux/macOS:
source venv/bin/activate
# Windows:
venv\Scripts\activate

# 安装核心依赖
pip install yt-dlp requests pydantic python-dotenv loguru

# 安装语音识别（二选一）
# 方案A：faster-whisper（轻量，CPU可用）
pip install faster-whisper

# 方案B：FunASR（中文效果更好，需GPU）
# pip install funasr modelscope torch torchaudio
```

---

## 第三步：安装 ffmpeg

### Windows
1. 下载：https://www.gyan.dev/ffmpeg/builds/
2. 解压到 `C:\ffmpeg`
3. 把 `C:\ffmpeg\bin` 加入系统 PATH

### macOS
```bash
brew install ffmpeg
```

### Linux (Ubuntu)
```bash
sudo apt install ffmpeg
```

验证安装：
```bash
ffmpeg -version
```

---

## 第四步：配置 API Keys

编辑 `config/.env`：

```bash
# DeepSeek（文案改写+分镜）- 必填
# 申请地址：https://platform.deepseek.com/
DEEPSEEK_API_KEY=sk-xxxxxxxxxxxxxxxxxxxxxxxx
DEEPSEEK_API_BASE=https://api.deepseek.com/v1
DEEPSEEK_MODEL=deepseek-chat

# MiniMax（视频/图片/TTS/音乐生成）- 必填
# 申请地址：https://www.minimaxi.com/
MINIMAX_API_KEY=xxxxxxxxxxxxxxxxxxxxxxxx
MINIMAX_API_BASE=https://api.minimaxi.com/v1

# 可选：可灵Kling（视频生成备选）
KLING_API_KEY=
```

---

## 第五步：创建数据目录

```bash
mkdir -p data/raw_videos data/processed data/output data/archive logs
```

---

## 第六步：测试运行

### 测试1：搜索B站视频
```bash
python skills/video-collector/search_bilibili.py --keyword "企业AI落地" --max-results 3
```

### 测试2：下载一个视频
```bash
python skills/video-collector/download.py --url "https://www.bilibili.com/video/BV1xx..."
```

### 测试3：提取文案
```bash
python skills/video-subtitle-extractor/transcribe.py \
  --input data/raw_videos/BV1xx.../video.mp4 \
  --output data/raw_videos/BV1xx.../transcript.json
```

### 测试4：AI改写
```bash
python skills/text-rewriter/rewrite.py \
  --input data/raw_videos/BV1xx.../transcript.json \
  --output data/processed/BV1xx.../rewritten.json \
  --style conversational
```

### 一键运行完整流水线
```bash
python scripts/run_pipeline.py --config config/pipeline_config.json
```

---

## 第七步：配置自动发布（可选）

### 安装 social-auto-upload 的额外依赖

```bash
cd tools/social-auto-upload
pip install -r requirements.txt
pip install playwright
playwright install chromium
```

### 登录各平台获取Cookie

```bash
# 抖音
python examples/get_douyin_cookie.py

# B站
python examples/get_bilibili_cookie.py

# 小红书
python examples/get_xiaohongshu_cookie.py

# 快手
python examples/get_kuaishou_cookie.py
```

---

## 常用命令速查

| 操作 | 命令 |
|------|------|
| 搜索视频 | `python skills/video-collector/search_bilibili.py --keyword "关键词"` |
| 下载视频 | `python skills/video-collector/download.py --url "视频URL"` |
| 提取文案 | `python skills/video-subtitle-extractor/transcribe.py --input video.mp4 --output out.json` |
| AI改写 | `python skills/text-rewriter/rewrite.py --input in.json --output out.json --style conversational` |
| 生成分镜 | `python skills/scene-generator/generate_scenes.py --input in.json --output out.json` |
| 一键流水线 | `python scripts/run_pipeline.py` |
| 查看状态 | `python skills/video-pipeline-orc/check_status.py` |
| 重试失败 | `python skills/video-pipeline-orc/retry_failed.py` |

---

## 可调配置

编辑 `config/pipeline_config.json`：

| 配置 | 位置 | 说明 |
|------|------|------|
| 改写风格 | `rewrite.style` | `conversational`口语 / `professional`专业 / `storytelling`故事 / `provocative`观点 |
| 画面比例 | `video_generate.aspect_ratio` | `9:16`竖屏（抖音） / `16:9`横屏（B站） |
| 发布模式 | `publish.mode` | `dry_run`模拟 / `review`人工确认 / `auto`全自动 |
| 搜索关键词 | `config/keywords.json` | 修改 `keywords` 数组 |

---

## 费用估算

| 服务 | 价格 | 说明 |
|------|------|------|
| DeepSeek | ~0.001元/千token | 改写+分镜，每条视频约0.01元 |
| MiniMax 视频生成 | ~0.5-2元/段 | 每段6-10秒，1分钟视频约5-10元 |
| MiniMax TTS | ~0.01元/次 | 旁白生成 |
| MiniMax 图片 | ~0.05元/张 | 分镜参考图 |
| **每条视频总成本** | **约5-15元** | 取决于视频长度和生成次数 |

---

## 常见问题

**Q: faster-whisper首次运行很慢？**
A: 首次运行会下载 large-v3 模型（约3GB），之后就会用缓存。如果想快，改成 `--model small`（约500MB，中文效果略差）。

**Q: yt-dlp下载B站视频失败？**
A: 运行 `pip install -U yt-dlp` 更新到最新版。B站经常更新反爬策略。

**Q: 自动发布报Cookie失效？**
A: 重新运行对应的 `get_xxx_cookie.py` 脚本获取新Cookie。

**Q: MiniMax视频生成超时？**
A: 单段6秒视频需1-5分钟生成，属于正常。在 `config/pipeline_config.json` 中可改 `segment_duration` 为更短的值。
