# 番茄助手前后端整合技术文档（当前落地版）

## 1. 项目目标
将“番茄图像识别 + 问答”能力整合到现有系统，实现：
1. 文本问答（`/chat/generate`）
2. 图像问答（上传图片后问答，`/chat/image-generate-upload`）
3. 一键启动模型/后端/前端并自动打开浏览器

## 2. 当前系统架构
1. 模型服务（Python/FastAPI，端口 `8000`）  
提供 `/generate`、`/image-generate`、`/health`，并支持检测超时、设备与是否启用 LLM 的环境变量控制。

2. 后端服务（Spring Boot，端口 `8080`）  
对外提供 `/chat/generate`、`/chat/image-generate`、`/chat/image-generate-upload`，并将请求转发到模型服务 `8000`。

3. 前端服务（Vite+Vue，端口 `5173`）  
开发模式通过 Vite 代理把 `/chat` 转发到后端，避免浏览器跨域引发 `Network Error`。

## 3. 关键实现与配置
### 3.1 后端关键配置
- 模型服务地址固定为 `127.0.0.1:8000`，减少 `localhost` 解析差异问题。
- 文件上传上限 `20MB`。
- RestTemplate 超时：连接 10s、读 300s。
- CORS 目前为开发便捷策略（全放开）。

### 3.2 前端关键改造
- 四个会话入口：`小番茄咨询 / 番茄图像问答 / 番茄数量预测 / 番茄植株分析`。
- 图像问答模式下增加文件选择与 `FormData` 上传（`prompt + image`）。
- 请求失败时显示真实后端错误信息，便于定位问题。
- 前端请求超时设置为 60s。

### 3.3 模型服务启动参数
- 默认使用 CPU 检测：`TOMATO_DETECT_DEVICE=cpu`
- 检测超时：`TOMATO_DETECT_TIMEOUT_SEC=20`
- 图像接口快速模式：`TOMATO_IMAGE_USE_LLM=0`

## 4. 启动与运行标准流程
1. 双击统一启动脚本 `start_tomato_assistant.bat`。  
脚本会依次启动模型、后端、前端，等待前端可访问后自动打开 `http://127.0.0.1:5173/main`。
2. 兼容入口 `start_magic_conch_all.bat` 已保留，会转调统一脚本。
3. 如需健康检查，运行 `check_magic_conch_services.bat` 验证 `8000/8080/5173`。

## 5. 常见故障与处理
1. `Network Error`
- 优先确认前端是否通过代理访问（开发环境 `BASE_URL=''` + Vite `/chat` 代理）。
- 确认后端是否重启（配置变更后必须重启）。

2. `8080 alive` 但偶发超时
- 自检脚本后端检查已放宽到 45s，减少误报。

3. 前端起不来
- 可单独运行 `start_frontend_5173.bat`，脚本会在缺失 `node_modules` 时自动安装依赖。

## 6. 脚本清单（已整理）
1. 统一启动：`start_tomato_assistant.bat`
2. 兼容入口：`start_magic_conch_all.bat`
3. 模型单独启动：`start_tomato_service.bat`
4. 模型分离 + 自检启动（备选）：`start_tomato_service_detached.bat`
5. 前端单独启动：`start_frontend_5173.bat`
6. 健康检查：`check_magic_conch_services.bat`

