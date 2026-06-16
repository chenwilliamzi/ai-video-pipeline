# 企业AI落地短视频自动化系统

## 目录结构

```
/workspace/
├── config/                    # 配置文件
│   ├── .env                   # API Keys（必填！）
│   ├── pipeline_config.json   # 流水线主配置
│   ├── keywords.json          # 搜索关键词
│   └── publish_targets.json   # 发布平台配置
│
├── skills/                    # 所有脚本（全在这里！）
│   ├── video-collector/        # 1. 收集视频
│   ├── video-subtitle-extractor/ # 2. 提取文案
│   ├── text-rewriter/         # 3. AI改写
│   ├── scene-generator/       # 4. 生成分镜
│   ├── video-creator/         # 5. 生成视频
│   ├── auto-publisher/        # 6. 自动发布
│   └── video-pipeline-orc/    # 7. 编排器（主控）
│
├── scripts/
│   └── run_pipeline.py        # 一键运行入口
│
├── data/                      # 运行时数据
│   ├── raw_videos/            # 原始视频+字幕
│   ├── processed/             # 改写文案+分镜
│   └── output/                # 最终视频+发布结果
│
└── tools/
    └── social-auto-upload/    # 自动发布工具
```

## 快速开始

### 1. 配置 API Keys

编辑 `config/.env`：
```bash
DEEPSEEK_API_KEY=sk-xxx       # 必填！文案改写+分镜
MINIMAX_API_KEY=xxx           # 必填！视频/图片/TTS/音乐
```

### 2. 一键运行

```bash
# 完整流水线（收集→提取→改写→分镜→生成→发布）
python3 /workspace/scripts/run_pipeline.py

# 只运行到分镜为止
python3 /workspace/skills/video-pipeline-orc/run_pipeline.py --until scene_generate

# 查看状态
python3 /workspace/skills/video-pipeline-orc/check_status.py
```

### 3. 单独使用各模块

```bash
# 搜索B站视频
python3 /workspace/skills/video-collector/search_bilibili.py --keyword "企业AI落地"

# 下载视频
python3 /workspace/skills/video-collector/download.py --url "https://www.bilibili.com/video/BV1xx..."

# 提取文案
python3 /workspace/skills/video-subtitle-extractor/transcribe.py --input video.mp4 --output transcript.json

# AI改写（4种风格）
python3 /workspace/skills/text-rewriter/rewrite.py --input transcript.json --output rewritten.json --style conversational

# 生成分镜
python3 /workspace/skills/scene-generator/generate_scenes.py --input rewritten.json --output scenes.json
```
