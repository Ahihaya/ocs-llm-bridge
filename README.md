# ocs-llm-bridge

给 [OCS 网课助手](https://docs.ocsjs.com/) 用的本地 LLM 答题中继。

OCS 通过「题库配置」把题目发到本机中继，中继调用 OpenCode Go（OpenAI 兼容接口，默认 `deepseek-v4.1-flash`），再把答案按 OCS 能正确匹配的格式返回。

---

## 解决了什么痛点

**一句话**：OCS 的题库配置理论上可以直接指向模型 API，但**直接配基本跑不出去**，就算跑通了，返回的格式也常常是错的。这个中继就是把这些坑一次性填掉的中间层。

| 痛点 | 具体原因 | 中继怎么解决 |
|---|---|---|
| 自定义 API 直接配连不上 | ① `Authorization` 必须是 `Bearer sk-...`，少了 `Bearer ` 即使 key 正确也报 401；② 网课页面的 CSP（以及浏览器的本地网络访问限制）会拦截页面内的 `fetch` 到 localhost 或外网接口 | Key 只在本地 `config.json` 里，中继自动拼 `Bearer`；OCS 侧改用油猴 `GM_xmlhttpRequest` 访问本机，绕开页面 CSP |
| 报错全是 `TypeError: Failed to fetch` | OCS 的 `request()` 不检查 `response.ok`，401 也被当正常 JSON 解析；所有网络异常都被压成同一句 TypeError，根本看不出是 key 错、跨域还是服务没开 | 中继返回结构化错误并写入 `relay.log`，网络层错误和业务错误分得清 |
| 模型名过期 | 旧配置写的 `deepseek-chat` 已下线；OpenCode 上需要选平台实际提供的模型 ID | 默认模型改为 OpenCode Go 的 `deepseek-v4.1-flash` |
| 思考模式导致空答案 | 思考会消耗大量 token，`max_tokens` 给小了会被思考过程吃光，返回 `finish_reason: length`、`content` 为空 | 显式配置 `max_tokens: 4096`，用 `reasoning_effort` 控档，并检查 `finish_reason` 和空内容 |
| 联网与 JSON 模式冲突 | 带工具调用时 `response_format: json_object` 可能不兼容，模型输出不保证是纯 JSON | 带工具时自动去掉 `response_format`，从文本里提取 JSON；提取不到自动回退为不带工具重试一次 |
| 判断题「无法选择」 | OCS 5.8.0 的判断题分支不走 `splitAnswer`；若返回 `["A. 错"]`，会被 `clearString` 清洗成 `a错`，永远匹配不上，界面显示“无法选择，可能是题库答案错误” | 判断题返回裸词「对/错」，并通过 `mode: text` 让 OCS 的 handler 原样接收 |
| 答案对不上选项 | 模型可能返回描述性文字；OCS 的相似度匹配阈值只有 0.6，容易静默选错 | 返回前校验答案能否落到某个选项上，落不上就带上选项列表重试一次 |
| 重复调用慢又费钱 | OCS 会对同一题并发重复请求；同一门课的题也会反复出现 | 并发去重 + 结果缓存（`cache.json`） |
| 校情题瞎编 | 题目涉及本校（校史、校情、专业）时模型容易套别校信息或编造 | `school` 字段注入提示词 |
| 速度与准确率不好平衡 | 思考/联网写死在一个开关里不好调 | 两个开关独立，可全局改 `config.json`，也可单次在 `data` 里覆盖 |

**总结**：认证、跨域、模型名、思考/联网、答案格式、判断题匹配、重复请求，这些坑全部收进一个本地服务里处理；OCS 侧只需要一个能返回正确格式答案的接口。

---

## 它是怎么工作的

```
课程页面 → OCS 读取题目 → 本机中继 127.0.0.1:8787 → OpenCode Go API（解题）
                                    ↓                       ↑
                              整理答案格式        （需要时）模型调用 web_search
                                    ↓                       ↓
                         OCS 匹配选项并填回页面    DeepSeek 联网搜索（取结果）
```

API Key 不出本机、不受页面 CSP 限制，带缓存去重和答案格式校验。

---

## 功能特性

- 支持 **单选、多选、判断、填空** 四种题型
- **思考模式**（`thinking` / `reasoning_effort`）与 **联网搜索**（模型 function calling `web_search`）独立开关
- **搜索工具**：模型自己判断是否搜索并生成关键词，最多 2 次；搜索走 DeepSeek 自带 `deepseek_web_search`，不用会限流/验证码的网页抓取
- **答案校验**：模型给的答案对不上任何选项时自动重试一次
- **并发去重**：同一道题的并发请求合并为一次模型调用
- **结果缓存**（`cache.json`）：重复题 0ms 返回
- **学校提示词**：`school` 字段用于校情类题目
- **自测页**：浏览器打开即可直接输入题目测试

---

## 环境要求

- Node.js 18+（实测 v24）
- Windows（已提供 `start.bat` / `stop.bat` / `status.bat`）；Linux / macOS 直接 `node server.mjs`
- 一个可用的 OpenCode API Key，且对应工作区有 Go 订阅（或 Console 余额）
- （可选，搜索用）一个 DeepSeek API Key 并保证有余额；不配则默认复用 `apiKey`

---

## 使用方法

### 第 1 步：配置 API Key

复制 `config.example.json` 为 `config.json`（如果项目里没有 `config.json`），打开它：

```json
{
  "port": 8787,
  "apiKey": "oc_sk_REPLACE_WITH_YOUR_OPENCODE_API_KEY",
  "baseUrl": "https://opencode.ai/inference/go/openai/v1/chat/completions",
  "model": "deepseek-v4.1-flash",
  "searchApiKey": "sk-REPLACE_WITH_YOUR_DEEPSEEK_API_KEY",
  "searchBaseUrl": "https://api.deepseek.com/chat/completions",
  "searchModel": "deepseek-flash",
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

Windows 直接双击 `start.bat`（会在后台静默启动，并自动打印健康检查结果），或者命令行：

```bash
node server.mjs
```

看到下面几行说明启动成功：

```
中继已启动: http://127.0.0.1:8787
OpenCode Go 模型: deepseek-v4.1-flash | 搜索: DeepSeek deepseek-flash | 思考: 开 | 联网: 开
```

启动成功后 `start.bat` 窗口会自动关闭，中继在后台运行，日志写入 `relay.log`。要停止请双击 `stop.bat`。

### 第 3 步：自检

浏览器打开 <http://127.0.0.1:8787/>，页面里有自测表单：填一道题、点「发送」，能返回答案就说明中继正常。

也可以只检查健康状态：<http://127.0.0.1:8787/health>，正常返回：

```json
{ "ok": true, "provider": "opencode-go", "model": "deepseek-v4.1-flash", "keySet": true, "searchApiKeySet": true, "thinking": true, "webSearch": true, "searchBackend": "deepseek-web-search" }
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
| 启动中继 | 双击 `start.bat`，后台静默运行，无需保留窗口 |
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
| 思考开 + 联网关 | 普通知识题，约 1~5 秒 |
| 思考开 + 联网开 | 模型按需调用搜索，校情题/时效题约 5~25 秒 |
| 思考关 + 联网关 | 最快，简单题约 1 秒 |
| 思考关 + 联网开 | 需要搜索时仍会搜索，但思考更省 token |

> `thinking` 开时按 `reasoningEffort` 传 `reasoning_effort`（`low` / `high` / `max`）；关时传 `none`。
> 联网搜索通过模型 function calling 调用 `web_search` 工具实现：模型决定是否搜索、生成关键词，中继用 `searchApiKey` 调 DeepSeek 自带 `deepseek_web_search` 取回摘要和来源，再交回 OpenCode Go 模型作答。

---

## 配置说明（config.json）

| 字段 | 说明 |
|---|---|
| `port` | 监听端口，默认 8787 |
| `apiKey` | 模型服务 API Key（切勿提交到仓库） |
| `baseUrl` | 对话接口地址，默认 `https://opencode.ai/inference/go/openai/v1/chat/completions` |
| `model` | 模型 ID，默认 `deepseek-v4.1-flash`（Go 订阅模型） |
| `searchApiKey` | 搜索用 DeepSeek API Key；不填则复用 `apiKey` |
| `searchBaseUrl` | DeepSeek 接口地址，默认 `https://api.deepseek.com/chat/completions` |
| `searchModel` | 搜索模型，默认 `deepseek-flash` |
| `school` | 学校名，用于校情题提示词；留空则不加 |
| `thinking` | 默认是否开启思考模式 |
| `reasoningEffort` | 思考强度：`low` / `high` / `max`（关闭思考时为 `none`） |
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

联网模式下带工具时没有 `response_format` 兜底，模型可能输出非 JSON；中继会自动回退为不带工具重试一次。若仍为空，查看 `relay.log` 里的 `ERROR` 行。

**返回 `模型 HTTP 402` / `403`**

- `402`：OpenCode Console 余额为空，或 Go 订阅的额度用尽；去 OpenCode Console 的 Billing 充值/查看额度。
- `403`：`*-free` 免费模型只能在 OpenCode 客户端内使用，外部 API 即使有 Key 也会被拒。请用 Go 订阅模型（如 `deepseek-v4.1-flash`，接口在 `/inference/go/...`）或付费 Console 模型。

**搜索没有生效**

搜索走 DeepSeek 自带 `deepseek_web_search`（用 `searchApiKey`，不与解题模型共用同一把 Key）。`relay.log` 里能看到 `↳ 搜索(n,deepseek): 关键词`。如果搜索没生效，先检查 DeepSeek 账户余额以及 `searchApiKey` 是否正确。

**多选题显示「给出的答案和选项不匹配」**

可能原因有两个，均已在中继里处理：

- 模型只返回了字母（如 `A.`、`ABD`）：中继会把字母按当前题目的选项顺序映射回选项原文；同时提示词禁止只返回字母。
- 缓存里存过旧的坏答案：启动时会跳过 `["A."]` 这类缓存值，也可以手动删除 `cache.json` 后重启。

另外，OCS 少数多选题会以 `type: unknown` 发来，中继现在同样按选择题做匹配校验与重试。

**一点都连不上**

双击 `status.bat` 看端口是否在监听并查看最近日志；也可以直接打开 `relay.log`。

**OCS 报「题库请求超时」但中继进程还在**

旧版 `start.bat` 会保留控制台窗口，Windows 控制台进入“选择/暂停”状态后 Node 写 `console.log` 会被冻结，表现为端口还在监听但请求永远不返回。现在已改为 `wscript` + `start-hidden.vbs` 后台启动，并且中继只写 `relay.log` 不写控制台；重新运行一次 `stop.bat`、`start.bat` 即可恢复。

---

## 免责声明

本项目仅供个人学习与交流。使用自动化工具答题可能违反课程平台协议与学校的学术诚信要求，由此产生的后果由使用者自行承担。请勿将 API Key 提交到公开仓库。
