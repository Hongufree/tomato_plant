# 番茄智能问答与图像分析系统技术实现说明

## 1. 项目总体实现思路

本项目采用“前端交互 + Java 后端网关 + Python AI 模型服务”的三层结构实现。

用户在 Vue 前端页面中输入番茄相关问题或上传番茄图片。前端通过 HTTP 请求访问 Spring Boot 后端。后端负责参数校验、文件接收、统一结果封装和请求转发。Python 模型服务负责实际的文本生成、图像分析、番茄目标检测和健康状态返回。

整体调用链如下：

```text
浏览器前端 Vue/Vite
  -> Spring Boot 后端 /chat/*
  -> Python FastAPI 模型服务 127.0.0.1:8000
  -> 本地 ChatGLM 问答模型 + YOLO 番茄检测模型
  -> 返回分析结果
```

## 2. 前端技术实现

### 2.1 Vue 3 单页应用

前端使用 Vue 3 构建单页应用，页面入口位于 `magic_conch_frontend/src/main.js`，核心聊天页面位于 `magic_conch_frontend/src/views/content/chat/ChatPage.vue`。

实现方法：

1. 使用 Vue 的组合式 API 管理页面状态。
2. 使用 `ref` 保存用户输入、当前会话、上传图片和加载状态。
3. 使用 `computed` 判断当前会话是否为图像问答模式，并决定是否允许发送消息。
4. 用户发送问题后，页面先追加用户消息，再追加一条“正在思考”的 AI 占位消息。
5. 请求完成后，将占位消息内容替换为后端返回的真实回答。

核心状态包括：

```js
const historyList = ref([...])
const currentConversationIndex = ref(0)
const userInput = ref('')
const selectedImageFile = ref(null)
const selectedImageName = ref('')
```

这种实现方式让前端能够在不刷新页面的情况下完成多轮聊天、图片选择、结果展示和错误提示。

### 2.2 Vue Router 路由管理

前端使用 `vue-router` 管理页面跳转，路由配置位于 `magic_conch_frontend/src/router/index.js`。

实现方法：

1. 将登录页、主页面、聊天页面等组件注册为路由。
2. 用户访问 `/main` 后进入主功能页面。
3. 主页面内部展示智能问答相关入口。

通过路由拆分，项目可以把登录页、主界面、聊天界面分离管理，后续扩展“数量预测”“植株分析”等页面时不需要改动核心入口结构。

### 2.3 Element Plus UI 组件

前端引入 Element Plus 提供图标、按钮和消息提示能力。

实现方法：

1. 在聊天输入区使用 `el-icon` 展示链接、麦克风、发送等图标。
2. 使用 `el-button` 实现圆形发送按钮。
3. 使用 `ElMessage` 在用户未选择图片、请求失败等场景中弹出提示。

示例逻辑：

```js
if (isImageQaConversation.value && !selectedImageFile.value) {
  ElMessage.warning('请先选择一张图片')
  return
}
```

Element Plus 主要承担基础交互组件和提示反馈，避免手写大量通用 UI 行为。

### 2.4 Axios 请求封装

前端使用 Axios 与后端通信，请求封装位于 `magic_conch_frontend/src/utils/request.js`。

实现方法：

1. 使用 `axios.create` 创建统一请求实例。
2. 通过 `baseURL` 控制开发环境和生产环境的后端地址。
3. 设置 `timeout: 60000`，避免模型推理时间较长时过早中断。
4. 响应拦截器统一返回 `response.data`。
5. 封装 `get` 和 `post` 方法供页面调用。

接口配置位于 `magic_conch_frontend/src/api/config.js`：

```js
export const API = {
  GENERATE: '/chat/generate',
  IMAGE_GENERATE: '/chat/image-generate',
  IMAGE_GENERATE_UPLOAD: '/chat/image-generate-upload',
}
```

这样前端页面只需要关心业务接口名称，不需要在组件中硬编码完整请求地址。

### 2.5 图片上传实现

图像问答功能通过 HTML 文件输入框和 `FormData` 实现。

实现方法：

1. 页面仅在“番茄图像问答”会话中显示图片选择区域。
2. 文件选择框限制 `accept="image/*"`。
3. 用户选择图片后，将文件对象保存到 `selectedImageFile`。
4. 发送时创建 `FormData`。
5. 向 `FormData` 中追加 `prompt` 和 `image`。
6. 使用 `post(API.IMAGE_GENERATE_UPLOAD, formData)` 上传到后端。

核心流程：

```js
const formData = new FormData()
formData.append('prompt', prompt)
formData.append('image', selectedImageFile.value)
res = await post(API.IMAGE_GENERATE_UPLOAD, formData)
```

这种方式适合浏览器上传二进制图片文件，也便于 Spring Boot 后端使用 `MultipartFile` 接收。

### 2.6 Vite 开发服务器与接口代理

前端开发服务器使用 Vite，配置文件位于 `magic_conch_frontend/vite.config.js`。

实现方法：

1. Vite 固定监听 `127.0.0.1:5173`。
2. 开发环境中将 `/chat` 请求代理到 `http://127.0.0.1:8080`。
3. 前端开发环境 `BASE_URL` 设置为空字符串，让浏览器请求当前 Vite 服务。
4. Vite 再把 `/chat` 请求转发给 Spring Boot 后端。

代理配置：

```js
server: {
  host: '127.0.0.1',
  port: 5173,
  proxy: {
    '/chat': {
      target: 'http://127.0.0.1:8080',
      changeOrigin: true,
    },
  },
}
```

该方案解决了浏览器跨域请求容易出现的 `Network Error` 问题。

## 3. 后端技术实现

### 3.1 Spring Boot Web 服务

后端使用 Spring Boot 3.2.3，Java 版本为 17，项目配置位于 `magic_conch_backend/pom.xml`。

主要依赖：

1. `spring-boot-starter-web`：提供 REST API、Controller、JSON 序列化和内嵌 Web 容器。
2. `httpclient5`：增强 HTTP 客户端能力。
3. `commons-lang3`：提供字符串等工具方法。
4. `mysql-connector-j`：预留 MySQL 数据库连接能力。
5. `spring-boot-starter-test`：提供测试能力。

后端启动类位于：

```text
magic_conch_backend/src/main/java/com/spongebob/magic_conch_backend/MagicConchBackendApplication.java
```

启动后默认提供 `8080` 端口服务。

### 3.2 Controller 接口层

聊天接口位于 `ChatController.java`，统一挂载在 `/chat` 路径下。

已实现接口：

```text
GET  /chat/generate
POST /chat/image-generate
POST /chat/image-generate-upload
```

实现方法：

1. `/chat/generate` 接收文本参数 `prompt`。
2. `/chat/image-generate` 接收 JSON 请求体，包含 `prompt` 和 `imagePath`。
3. `/chat/image-generate-upload` 接收 `multipart/form-data`，包含文本问题和图片文件。
4. Controller 层先校验参数是否为空。
5. 参数合法后调用 `ChatService`。
6. 捕获异常后返回统一错误结构。

文件上传接口的核心处理流程：

```text
接收 MultipartFile
  -> 提取原始文件后缀
  -> 创建临时文件
  -> 将上传图片保存到临时文件
  -> 调用模型服务
  -> 删除临时文件
  -> 返回 AI 分析结果
```

这种做法避免了长期保存用户上传图片，同时能满足 Python 模型服务通过本地路径读取图片的要求。

### 3.3 Service 业务层

业务接口位于 `ChatService.java`，实现类位于 `ChatServiceImpl.java`。

实现方法：

1. `callAiForOneReply(prompt)` 负责文本问答。
2. `callAiForImageReply(prompt, imagePath)` 负责图像问答。
3. 使用 `UriComponentsBuilder` 拼接模型服务地址和查询参数。
4. 使用 `RestTemplate.getForObject` 调用 Python 模型服务。
5. 将模型服务返回的 `generated_text` 提取为字符串返回给 Controller。

文本问答调用链：

```text
/chat/generate
  -> ChatService.callAiForOneReply
  -> http://127.0.0.1:8000/generate?prompt=...
```

图像问答调用链：

```text
/chat/image-generate-upload
  -> ChatService.callAiForImageReply
  -> http://127.0.0.1:8000/image-generate?prompt=...&imagePath=...
```

### 3.4 RestTemplate 超时配置

后端通过 `RestTemplateConfig.java` 配置模型服务调用超时。

实现方法：

```java
return builder
  .setConnectTimeout(Duration.ofSeconds(10))
  .setReadTimeout(Duration.ofSeconds(300))
  .build();
```

其中：

1. 连接超时为 10 秒，用于判断模型服务是否可连接。
2. 读取超时为 300 秒，用于兼容本地大模型加载和推理耗时较长的情况。

该配置可以降低本地模型推理慢导致后端提前报错的概率。

### 3.5 AI 服务地址配置

模型服务地址通过 `application.properties` 配置：

```properties
ai.service.host=127.0.0.1
ai.service.port=8000
```

对应配置类为 `AiServiceConfig.java`。

实现方法：

1. 使用 `@ConfigurationProperties(prefix = "ai.service")` 读取配置。
2. 将 `host` 和 `port` 组合为模型服务基础地址。
3. Service 层通过 `aiServiceConfig.getBaseUrl()` 获取地址。

最终生成的地址格式为：

```text
http://127.0.0.1:8000
```

使用 `127.0.0.1` 而不是 `localhost`，可以减少不同系统环境中 `localhost` 解析到 IPv6 或其他地址时造成的连接问题。

### 3.6 跨域 CORS 配置

后端跨域配置位于 `WebConfig.java`。

实现方法：

1. 对所有路径 `/**` 开放跨域。
2. 允许所有来源、方法和请求头。
3. 暴露所有响应头。
4. 设置预检请求缓存时间为 3600 秒。

配置方式：

```java
registry.addMapping("/**")
  .allowedOriginPatterns("*")
  .allowedMethods("*")
  .allowedHeaders("*")
  .exposedHeaders("*")
  .allowCredentials(false)
  .maxAge(3600);
```

该配置适合本地开发和演示阶段。若进入生产环境，应收紧允许的来源、方法和请求头。

### 3.7 统一响应结构

后端通过 `Result.java` 封装统一返回结构。

返回字段：

```text
code: 状态码
msg: 提示信息
data: 实际数据
```

实现方法：

1. 成功时调用 `Result.success()` 或 `Result.success(data)`。
2. 失败时调用 `Result.error(...)`。
3. Controller 不直接返回裸字符串，而是返回统一 JSON 对象。

前端通过 `res.code === 100` 判断是否成功，并读取 `res.data` 展示模型回复。

### 3.8 文件上传限制

后端在 `application.properties` 中设置上传文件大小：

```properties
spring.servlet.multipart.max-file-size=20MB
spring.servlet.multipart.max-request-size=20MB
```

实现方法：

1. 限制单个文件最大 20MB。
2. 限制整个 multipart 请求最大 20MB。
3. 避免过大的图片文件占用过多内存或导致服务长时间阻塞。

## 4. Python 模型服务技术实现

### 4.1 FastAPI 模型服务

可移植包中的模型服务位于：

```text
tomato_dl_merge_portable_bundle/service/tomato_dl_merge_service.py
```

服务使用 FastAPI 提供 HTTP 接口，默认运行在 `0.0.0.0:8000`。

已实现接口：

```text
GET /generate
GET /image-generate
GET /health
```

实现方法：

1. `/generate` 接收文本问题并调用本地问答模型。
2. `/image-generate` 接收文本问题和图片路径，完成图像分析与检测。
3. `/health` 返回模型路径、YOLO 权重路径、CUDA 状态、检测设备和图像问答模式。
4. 使用 `uvicorn.run` 启动服务。

### 4.2 本地大语言模型加载

模型加载逻辑封装在 `TomatoExpertModel` 类中。

实现方法：

1. 模型目录默认读取 `models/merge`。
2. 使用 `AutoTokenizer.from_pretrained` 加载 tokenizer。
3. 使用 `AutoModel.from_pretrained` 加载本地模型。
4. 设置 `trust_remote_code=True` 兼容 ChatGLM 类模型的自定义代码。
5. 设置 `local_files_only=True`，保证模型从本地文件读取，适合离线运行。
6. 如果检测到 CUDA，则将模型转为 half 精度并放到 GPU。
7. 调用 `model.chat(tokenizer, prompt, history=[])` 生成回答。

核心流程：

```text
加载 tokenizer
  -> 加载 AutoModel
  -> 判断 CPU/GPU
  -> model.eval()
  -> 调用 chat 生成文本
```

### 4.3 YOLO 番茄目标检测

番茄检测逻辑封装在 `TomatoDetector` 类中。

实现方法：

1. 默认读取 YOLO 权重 `models/yolo/yolo11n_best.pt`。
2. 使用 `ultralytics.YOLO` 加载目标检测模型。
3. 调用 `model.predict` 对上传图片进行检测。
4. 设置置信度阈值 `conf=0.25`。
5. 设置输入尺寸 `imgsz=640`。
6. 根据检测类别统计 `Riped` 和 `UnRiped` 数量。
7. 返回检测框、类别、置信度和成熟/未成熟统计。

返回结构包含：

```text
counts: 成熟和未成熟番茄数量
detections: 每个目标的类别、置信度、检测框坐标
```

### 4.4 图像基础特征分析

除了 YOLO 检测，服务还通过 Pillow 对图片进行基础像素分析。

实现方法：

1. 使用 `Image.open(image_path)` 打开图片。
2. 转换为 RGB 格式。
3. 读取图片宽高。
4. 遍历像素，统计红色占优像素比例和绿色占优像素比例。
5. 计算平均亮度。
6. 根据红绿比例推断成熟趋势。
7. 根据亮度给出画面明暗提示。

该模块用于在 YOLO 未检测到明确目标时提供兜底分析，也可以辅助生成更完整的图像摘要。

### 4.5 图像问答生成策略

图像问答支持两种模式，由环境变量 `TOMATO_IMAGE_USE_LLM` 控制。

#### 快速模式

当 `TOMATO_IMAGE_USE_LLM=0` 时，服务不调用大语言模型，而是直接根据图像摘要和 YOLO 检测结果拼接结构化报告。

优点：

1. 响应速度快。
2. 对 CPU 环境友好。
3. 适合演示和普通本地电脑运行。

#### LLM 增强模式

当 `TOMATO_IMAGE_USE_LLM=1` 时，服务会构造包含图片路径、成熟统计、检测详情、图像摘要和用户问题的综合 prompt，再调用本地大模型生成自然语言建议。

优点：

1. 回答更自然。
2. 可以结合用户问题生成更贴近场景的管理建议。
3. 适合有 GPU 或推理资源较充足的环境。

### 4.6 检测超时保护

YOLO 检测通过 `predict_with_timeout` 增加超时控制。

实现方法：

1. 将检测任务放入独立线程执行。
2. 主线程等待 `DETECT_TIMEOUT_SEC` 秒。
3. 如果检测超时或异常，则返回空检测结果。
4. 图像问答流程继续执行，不会因为检测模型卡住导致整个接口不可用。

默认超时由环境变量控制：

```text
TOMATO_DETECT_TIMEOUT_SEC=20
```

该设计提高了本地模型服务的稳定性。

### 4.7 健康检查接口

模型服务提供 `/health` 接口。

返回内容包括：

1. 服务状态。
2. 本地问答模型目录。
3. YOLO 权重路径。
4. CUDA 是否可用。
5. 当前设备名称。
6. 检测设备。
7. 检测超时时间。
8. 图像问答是否启用 LLM。

健康检查用于启动脚本和人工排查，可以快速确认模型服务是否正常启动。

## 5. 本地模型与运行环境实现

### 5.1 本地模型文件组织

项目中包含本地模型目录：

```text
merge/
tomato_dl_merge_portable_bundle/models/merge/
```

模型文件包含：

1. `config.json`
2. `tokenizer_config.json`
3. `tokenizer.model`
4. `modeling_chatglm.py`
5. `configuration_chatglm.py`
6. 多个 `pytorch_model-000xx-of-00015.bin` 分片
7. `pytorch_model.bin.index.json`

这种结构是 Hugging Face Transformers 本地模型加载格式。Python 服务通过 `AutoTokenizer` 和 `AutoModel` 直接从本地目录加载，无需联网下载。

### 5.2 可移植 Python 环境

可移植包中包含独立 Python 环境：

```text
tomato_dl_merge_portable_bundle/python_env/python.exe
```

实现方法：

1. 启动脚本直接调用包内 Python。
2. 不依赖系统全局 Python。
3. 模型服务、依赖库和模型文件放在同一包内。
4. 更适合复制到其他 Windows 机器上演示或运行。

### 5.3 缓存目录隔离

Python 服务设置了 Hugging Face 和 YOLO 的缓存目录：

```text
runtime/hf-cache
runtime/hf-modules
runtime/yolo-config
```

实现方法：

1. 启动时创建缓存目录。
2. 设置 `HF_HOME`、`TRANSFORMERS_CACHE`、`HF_MODULES_CACHE`、`YOLO_CONFIG_DIR` 环境变量。
3. 避免模型运行时把缓存写到用户系统目录。
4. 提升可移植包的独立性和可控性。

## 6. 启动与运维脚本实现

### 6.1 统一启动脚本

统一启动脚本为：

```text
start_tomato_assistant.bat
```

实现方法：

1. 检查模型服务启动脚本是否存在。
2. 检查后端 `mvnw.cmd` 是否存在。
3. 检查前端 `package.json` 是否存在。
4. 使用 `start` 分别打开模型服务、后端服务和前端服务窗口。
5. 循环检测前端 `http://127.0.0.1:5173` 是否可访问。
6. 前端可访问后自动打开 `http://127.0.0.1:5173/main`。

启动顺序：

```text
模型服务 8000
  -> 后端服务 8080
  -> 前端服务 5173
  -> 自动打开浏览器
```

### 6.2 模型服务启动脚本

模型服务启动脚本为：

```text
start_tomato_service.bat
```

实现方法：

1. 指向可移植包根目录。
2. 使用包内 `python_env/python.exe`。
3. 启动 `service/tomato_dl_merge_service.py`。
4. 设置检测设备为 CPU。
5. 设置检测超时为 20 秒。
6. 默认关闭图像问答的大模型增强模式。

关键环境变量：

```text
TOMATO_DETECT_DEVICE=cpu
TOMATO_DETECT_TIMEOUT_SEC=20
TOMATO_IMAGE_USE_LLM=0
```

这样可以优先保证普通电脑上的可运行性。

### 6.3 健康检查脚本

健康检查脚本为：

```text
check_magic_conch_services.bat
```

实现方法：

1. 请求 `http://127.0.0.1:8000/health` 检查模型服务。
2. 请求 `http://127.0.0.1:8080/chat/generate?prompt=test` 检查后端和模型链路。
3. 请求 `http://127.0.0.1:5173` 检查前端服务。
4. 输出 `[OK]` 或 `[FAIL]` 提示服务状态。

该脚本用于快速定位是模型服务、后端服务还是前端服务没有启动成功。

## 7. 数据流实现

### 7.1 文本问答数据流

```text
用户输入问题
  -> Vue 调用 GET /chat/generate
  -> Vite 代理转发到 Spring Boot 8080
  -> ChatController 校验 prompt
  -> ChatServiceImpl 调用 Python /generate
  -> Python 加载本地大模型生成回答
  -> Spring Boot 封装 Result
  -> Vue 展示回答
```

### 7.2 图像问答数据流

```text
用户选择图片并输入问题
  -> Vue 构造 FormData
  -> POST /chat/image-generate-upload
  -> Spring Boot 接收 MultipartFile
  -> 保存为临时图片文件
  -> 调用 Python /image-generate
  -> Python 读取图片
  -> Pillow 生成图像摘要
  -> YOLO 检测成熟/未成熟番茄
  -> 快速模式生成报告或 LLM 模式生成自然语言建议
  -> Spring Boot 删除临时文件
  -> Vue 展示图像分析结果
```

## 8. 异常处理实现

### 8.1 前端异常处理

前端在请求失败时读取后端错误信息：

```js
const backendMsg = error?.response?.data?.msg || error?.message
```

实现效果：

1. 后端返回明确错误时，页面展示后端错误。
2. 网络中断或服务未启动时，页面展示连接失败提示。
3. 用户未选择图片时，在请求前直接拦截并提示。

### 8.2 后端异常处理

后端 Controller 使用 `try/catch` 捕获异常。

实现效果：

1. 参数为空时返回参数错误。
2. 模型服务调用异常时返回统一错误结构。
3. 上传图片临时文件在 `finally` 中删除。

### 8.3 模型服务异常处理

Python 服务对图像路径、图片格式和模型推理异常进行处理。

实现效果：

1. 图片不存在时返回 400。
2. 图片无法识别时返回 400。
3. 图像生成流程异常时返回 500。
4. YOLO 检测异常时返回空检测结果，不阻断整体图像问答。

## 9. 当前已完成能力

1. Vue 聊天式前端界面。
2. 多会话入口，包括文本咨询和图像问答。
3. 图片上传与前端文件状态管理。
4. Axios 请求封装。
5. Vite 本地代理。
6. Spring Boot REST 接口。
7. Multipart 图片接收。
8. 后端统一返回结构。
9. 后端调用本地 Python 模型服务。
10. FastAPI 模型服务。
11. 本地 ChatGLM 类模型文本生成。
12. YOLO 番茄成熟/未成熟检测。
13. Pillow 图像基础像素分析。
14. 图像问答快速报告模式。
15. 图像问答 LLM 增强模式预留。
16. 模型服务健康检查。
17. 一键启动脚本。
18. 三服务健康检查脚本。
19. 可移植 Python 和模型包。

## 10. 后续可优化方向

1. 修复部分 Java、Python 文件和文档中的中文编码乱码。
2. 将图像检测框坐标返回前端并绘制到图片上。
3. 为“番茄数量预测”和“番茄植株分析”补充独立页面和专用接口。
4. 增加对话历史持久化，可使用 MySQL 或本地存储。
5. 将模型服务错误日志写入独立日志文件，方便演示现场排查。
6. 增加图片类型、图片大小和图片分辨率的前后端双重校验。
7. 生产环境收紧 CORS 策略，限制允许访问的域名。
8. 增加后端接口单元测试和端到端联调测试。
9. 增加模型推理耗时统计，前端展示“分析中”进度状态。
10. 支持 GPU/CPU 模式切换配置，方便在不同机器上运行。
