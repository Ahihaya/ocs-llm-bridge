# ocs-llm-bridge

给 [OCS 网课助手](https://docs.ocsjs.com/) 用的本地 LLM 答题中继。

OCS 通过「题库配置」把题目发到本机中继，中继调用 DeepSeek（或任何 OpenAI 兼容接口），再把答案按 OCS 能正确匹配的格式返回。

```
课程页面 → OCS 读取题目 → 本机中继 127.0.0.1:8787 → DeepSeek
                                    ↓
                              整理答案格式
                                    ↓
                         OCS 匹配选项并填回页面
```

这样做的好处：API Key 不出本机、不受页面跨域/CSP 限制、带缓存去重和答案格式校验。

---

## 功能特性

- 支持 **单选、多选、判断、填空** 四种题型
- **思考模式**（`thinking`）与 **联网搜索**（`deepseek_web_search`）独立开关
- **答案校验**：模型给的答案对不上任何选项时自动重试一次
- **并发去重**：同一道题的并发请求合并为一次模型调用
- **结果缓存**（`cache.json`）：重复题 0ms 返回
- **学校提示词**：`school` 字段用于校情类题目
- **自测页**：浏览器打开即可直接输入题目测试

---

## 环境要求

- Node.js 18+（实测 v24）
- Windows（已提供 `start.bat` / `stop.bat` / `status.bat`）；Linux / macOS 直接 `node server.mjs`
- 一个可用的模型 API Key（DeepSeek 或其他 OpenAI 兼容服务）

---

## 使用方法

### 第 1 步：配置 API Key

复制 `config.example.json` 为 `config.json`（如果项目里没有 `config.json`），打开它：

```json
{
  "port": 8787,
  "apiKey": "sk-REPLACE_WITH_YOUR_API_KEY",
  "baseUrl": "https://api.deepseek.com/chat/completions",
  "model": "deepseek-flash",
  "school": "",
  "thinking": true,
  "reasoningEffort": "low",
  "webSearch": true,
  "maxTokens": 4096,
  "cache": true
}
```

把 `apiKey` 换成你自己的 Key。其他字段按需修改，见下方「配置说明」。

> `config.json` 已加入 `.gitignore`，不会被提交到仓库。**不要把它提交到任何公开地方。**

### 第 2 步：启动中继

Windows 直接双击 `start.bat`，或者命令行：

```bash
node server.mjs
```

看到下面几行说明启动成功：

```
中继已启动: http://127.0.0.1:8787
模型: deepseek-flash | 思考: 开 | 联网: 开
```

**保持这个窗口开着**（双击 `start.bat` 的情况）。关掉窗口或按 Ctrl+C 中继就停了。

### 第 3 步：自检

浏览器打开 <http://127.0.0.1:8787/>，页面里有自测表单：填一道题、点「发送」，能返回答案就说明中继正常。

也可以只检查健康状态：<http://127.0.0.1:8787/health>，正常返回：

```json
{ "ok": true, "model": "deepseek-flash", "keySet": true, "thinking": true, "webSearch": true }
```

### 第 4 步：在 OCS 里配置题库

打开 OCS 的「题库配置」（通用 → 全局设置 → 题库配置），粘贴下面这段：

```json
[
  {
    "name": "LLM · 本地中继",
    "homepage": "http://127.0.0.1:8787/",
    "url": "http://127.0.0.1:8787/ask",
    "method": "post",
    "type": "GM_xmlhttpRequest",
    "contentType": "json",
    "headers": { "Content-Type": "application/json" },
    "data": {
      "title": "${title}",
      "options": "${options}",
      "type": "${type}"
    },
    "handler": "return (res) => { if (!res || !res.ok || !Array.isArray(res.answers) || !res.answers.length) return undefined; if (res.mode === 'text') return [undefined, String(res.answers[0])]; return [undefined, JSON.stringify(res.answers)] }"
  }
]
```

保存后刷新页面。

> **`type` 必须是 `GM_xmlhttpRequest`**，不能改成 `fetch`。智慧树等网课页面的 CSP 会拦截页面内对 localhost 的 `fetch`，表现为 `TypeError: Failed to fetch`；走油猴扩展的后台请求可以绕开。OCS 5.x 脚本头已自带 `@connect 127.0.0.1`，不需要改脚本。
>
> 这段配置**不含 API Key**，Key 只在本地 `config.json` 里。

### 第 5 步：开始答题

打开课程答题页，在 OCS 面板点开始答题。

建议第一次先把答题方式设成 **「不保存也不提交」**，跑一两题确认选项能正确选中。

---

## 日常使用

| 操作 | 做法 |
|---|---|
| 启动中继 | 双击 `start.bat`，窗口别关 |
| 停止中继 | 双击 `stop.bat` |
| 查看状态 | 双击 `status.bat`（显示健康状态和最近 15 条日志） |
| 清空缓存 | 停止中继，删除 `cache.json`，再启动 |
| 修改配置 | 改 `config.json` 后重启中继（`stop.bat` 再 `start.bat`） |
| 查看日志 | 打开 `relay.log`，或运行 `status.bat` |

**每次开机后需要启动一次中继**（或自己把 `start.bat` 加到启动项）。

如果 8787 端口被占用，改 `config.json` 的 `port`，并同步改 OCS 配置里的端口。

---

## 模式切换

两种方式：

**① 全局默认**：改 `config.json` 后重启中继

```json
"thinking": false,   // 关思考（更快，约 0.4~1 秒）
"webSearch": false   // 关联网（更快）
```

**② 单次覆盖**：在 OCS 题库配置的 `data` 里加字段（值必须是字符串）

```json
"data": {
  "title": "${title}",
  "options": "${options}",
  "type": "${type}",
  "search": "true",
  "thinking": "true"
}
```

| 组合 | 说明 |
|---|---|
| 思考开 + 联网关 | 默认，大多数课程题 1~8 秒 |
| 思考开 + 联网开 | 深度搜索，15~30 秒，适合校情题、时效题 |
| 思考关 + 联网关 | 最快，简单题 |
| 思考关 + 联网开 | 快速联网，2 秒左右 |

> 联网搜索只有 `deepseek-flash` 支持，模型请保持 `deepseek-flash`。

---

## 配置说明（config.json）

| 字段 | 说明 |
|---|---|
| `port` | 监听端口，默认 8787 |
| `apiKey` | 模型服务 API Key（切勿提交到仓库） |
| `baseUrl` | 对话接口地址，默认 `https://api.deepseek.com/chat/completions` |
| `model` | 模型名，默认 `deepseek-flash` |
| `school` | 学校名，用于校情题提示词；留空则不加 |
| `thinking` | 默认是否开启思考模式 |
| `reasoningEffort` | 思考强度：`low` / `high` / `max` |
| `webSearch` | 默认是否开启联网搜索 |
| `maxTokens` | 输出 token 上限 |
| `cache` | 是否启用缓存 |

---

## API

### `POST /ask`

请求体：

```json
{
  "title": "题干",
  "options": "A. 选项1\nB. 选项2",
  "type": "single",
  "thinking": true,
  "search": false
}
```

`type` 可取 `single` / `multiple` / `judgement` / `completion`。`thinking`、`search` 可省略。

返回：

```json
{
  "ok": true,
  "answers": ["A. 选项1"],
  "mode": "json",
  "searched": false,
  "cached": false,
  "ms": 850
}
```

- `mode` 为 `text` 时（判断题），`answers` 是单个裸词 `对` 或 `错`
- `searched` 表示这一轮是否真的触发了联网搜索
- 出错时返回 `{ "ok": false, "answers": [], "error": "..." }`

### 其他

- `GET /health` — 健康检查与当前配置
- `GET /` — 自测页

---

## 常见问题

**判断题显示「无法选择，可能是题库答案错误」**

OCS 5.8.0 的判断分支不走 `splitAnswer`，直接用原始答案字符串做 `clearString` 全等比较。如果返回 `["A. 错"]`，会被清洗成 `a错`，永远匹配不上。本中继对判断题返回裸词「对/错」，并在 `handler` 里按 `res.mode === 'text'` 直接交给 OCS。

**OCS 报 `TypeError: Failed to fetch`**

先确认中继已启动（浏览器能打开 <http://127.0.0.1:8787/>），再确认题库配置的 `type` 是 `GM_xmlhttpRequest`。

**回答为空或被截断**

联网模式下 DeepSeek 不允许带 `response_format`，模型可能输出非 JSON；中继会自动回退为不联网重试一次。若仍为空，查看 `relay.log` 里的 `ERROR` 行。

**一点都连不上**

双击 `status.bat` 看端口是否在监听；在命令行运行 `node server.mjs` 可以直接看到报错。

---

## 免责声明

本项目仅供个人学习与交流。使用自动化工具答题可能违反课程平台协议与学校的学术诚信要求，由此产生的后果由使用者自行承担。请勿将 API Key 提交到公开仓库。
