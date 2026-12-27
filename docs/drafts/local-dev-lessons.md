# 本地开发/运行经验教训（2026-12）

本文记录在本地运行本项目、接入字节 BytePlus ModelArk（豆包 Seedream）时踩过的坑与处理办法，方便后续排障。

## 1. 本地启动

环境要求：Node.js 20+、pnpm。

```bash
# 一键启动（首次会自动安装依赖）
./scripts/dev.sh

# 等价手动步骤
pnpm install
pnpm dev
```

- 默认地址：<http://localhost:5173>
- 无需先构建，也无需复制图片和数据：Vite 插件会直接挂载仓库里的 `data/`、`thumbs/`、`img/`
- `/mcp`、`/api/proxy` 在本地开发服务器同样可用
- 本地 ComfyUI 通过 `/comfy` 同源代理转发，默认 `http://127.0.0.1:8000`；如果使用 8188 端口：
  ```bash
  COMFYUI_URL=http://127.0.0.1:8188 ./scripts/dev.sh
  ```
- `scripts/build.sh` 是生成 Cloudflare 部署目录 `dist/` 的构建脚本，不是本地启动脚本

## 2. 配置与数据存放位置

- 生图 API Key 与全部接口配置保存在浏览器 `localStorage`，键名：`pose_atlas_api_config_v3`
  - 可通过 DevTools → Application → Local Storage 查看
  - 清除站点数据会一并删除
  - 服务端 `/api/proxy` 只做无状态转发，不保存 Key
- 生图历史、当前配方、待确认任务保存在 IndexedDB：`pose_atlas_studio_db` / `kv_store`
- `/studio` 与 `/character-studio` 共用同一份 `apiConfig`
- 内容数据来自静态 JSON（`data/*.json`）和本地图片，没有传统数据库

## 3. 接入 BytePlus 海外版方舟

在 `/settings` → Doubao 中配置：

- Base URL：`https://ark.ap-southeast.bytepluses.com/api/v3`
  - 填 `https://ark.ap-southeast.bytepluses.com` 也可以，前端会自动补 `/api/v3/images/generations`
- API Key：必须是 BytePlus ModelArk 控制台申请的 Key，国内火山引擎的 Key 不通用
- 模型：填写 BytePlus 控制台已开通的模型 ID 或推理接入点 `ep-...`

本地开发使用 `/api/proxy` 时，上游域名必须在白名单中：

- 默认已放行 `https://ark.cn-beijing.volces.com` 和 `https://ark.ap-southeast.bytepluses.com`
- 接入其它中转站/自定义域名时，可在启动时通过环境变量扩展：
  ```bash
  PROXY_ALLOWED_ORIGINS=https://api.example.com ./scripts/dev.sh
  ```
- 生产环境在 Cloudflare 环境变量或 `wrangler.jsonc` 中配置 `PROXY_ALLOWED_ORIGINS`

## 4. 踩坑记录

### 4.1 `[Doubao] The request targeted an endpoint that is currently closed or temporarily unavailable`

- 错误码：`InvalidEndpoint.ClosedEndpoint`，是火山/BytePlus 上游返回的业务错误，不是本地环境或前端 bug
- 含义：请求的推理接入点已停用、关闭或暂时不可用
- 排查：
  1. 使用 `ep-...` 接入点时，到方舟控制台确认接入点处于「运行中」
  2. 使用预置模型 ID 时，确认该模型已在账号下开通，且在当前地域可用
  3. 确认 Base URL 的地域与接入点所在地域一致
  4. 错误里的 `Request id` 可用于向平台提工单

### 4.2 `[Doubao] Target origin not allowed`

- 来源：本项目 `/api/proxy` 的白名单校验（`functions/api/proxy.ts`），状态码 403
- 原因：切换 Doubao 会自动开启代理，但目标域名不在默认白名单内
- 处理：
  - 将域名加入 `DEFAULT_ALLOWED_ORIGINS`（本次已加入 `https://ark.ap-southeast.bytepluses.com`）
  - 或启动时设置 `PROXY_ALLOWED_ORIGINS`

### 4.3 `[Doubao] The request failed because the image format is not supported by the API`

- 错误码：`InvalidParameter.UnsupportedImageFormat`
- 表面看是图片格式问题，真实原因在本地开发时可能是：**传给上游的图片 URL 返回的是 HTML**
- 过程：
  1. 默认「参考图传参方式」为 URL 模式
  2. 本地 `localhost` 下，`toPublicHttpsUrl()` 曾把本地相对路径改写为原图库公网源站地址
  3. 原图库源站没有角色卡路径，人像/服装/深度的路径映射也与源站不一致
  4. Cloudflare Pages 的 SPA fallback 对这些不存在的路径返回 200 + HTML 页面
  5. BytePlus 拉取 URL 得到 HTML，无法识别为图片，于是报 `UnsupportedImageFormat`
- 本次修复：
  - 本地开发的相对路径统一映射到已部署镜像域名 `https://ai-pose-gallery.anhao.app/`，该域名下 `img/`、`thumbs/` 与仓库路径一一对应
  - Base64 模式下仅透传 PNG/JPEG/WebP/BMP/GIF，AVIF、SVG 等格式先经 Canvas 转为 PNG
- 临时绕行：在 `/settings` 将「参考图传参方式」切换为「转 Base64 编码传输」，由浏览器直接读取本地图片转 PNG Data URL 发送给上游

## 5. 排障小技巧

- 用 curl 检查图片 URL 时不要只看 HTTP 200，要同时确认 `Content-Type` 和实际文件类型：
  ```bash
  curl -sS -D - -o /tmp/probe.bin "https://example.com/path/image.webp" | grep -iE '^HTTP/|^content-type'
  file /tmp/probe.bin
  ```
  SPA 站点对不存在的路径经常返回 `200 text/html`。
- 绕过前端直接验证方舟接口：
  ```bash
  curl -i https://ark.ap-southeast.bytepluses.com/api/v3/images/generations \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer $ARK_API_KEY" \
    -d '{"model":"ep-xxxx 或 模型 ID","prompt":"a cat","size":"2K","response_format":"url"}'
  ```
- 本地 URL 模式依赖公网可达的图片地址；涉及上传图片、三合一拼图或希望完全自包含时，优先使用 Base64 模式。
