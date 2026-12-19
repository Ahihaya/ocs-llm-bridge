# ocs-llm-bridge

给 [OCS 网课助手](https://docs.ocsjs.com/) 用的本地 LLM 答题中继。

OCS 通过题库配置（AnswererWrapper）把题目发给本机中继，中继调用 DeepSeek（或任何 OpenAI 兼容接口），把答案按 OCS 能正确匹配的格式返回。这样密钥和跨域都不在浏览器里折腾，且带缓存、并发去重和答案校验。

## 功能

- 支持单选、多选、判断、填空四种题型
- 思考模式（thinking）与联网搜索（deepseek_web_search）开关
- 选项校验：答案对不上任何选项时自动重试一次
- 并发去重：同一道题的并发请求合并为一次模型调用
- 结果缓存（cache.json），重复题 0ms 返回
- 学校提示词：校情类题目按指定学校的公开信息作答（config.json 的 `school`）
- 自测页：打开 http://127.0.0.1:8787/ 可直接输入题目测试

## 环境要求

- Node.js 18+（实测 v24）
- Windows（start.bat / stop.bat / status.bat）；其他系统可直接 `node server.mjs`

## 快速开始

1. 复制 `config.example.json` 为 `config.json`，填入你的 API Key：

   ```json
   "apiKey": "sk-你的key"
   ```

2. 启动（Windows 双击 `start.bat`，或命令行）：

   ```bash
   node server.mjs
   ```

   看到下面几行说明启动成功：

   ```
   中继已启动: http://127.0.0.1:8787
   模型: deepseek-flash | 思考: 开 | 联网: 开
   ```

3. 在 OCS 的「题库配置」里粘贴下面的配置：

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

> `type` 必须是 `GM_xmlhttpRequest`：智慧树等网课页面的 CSP 会拦截页面内的 `fetch` 到 localhost，表现为 `TypeError: Failed to fetch`。走油猴扩展的后台请求即可绕开。OCS 5.x 脚本头已自带 `@connect 127.0.0.1`，无需修改脚本头。

4. 打开 OCS 自动答题前先设“不保存也不提交”测一两题。

## 配置说明（config.json）

| 字段 | 说明 |
|---|---|
| `port` | 监听端口，默认 8787 |
| `apiKey` | 模型服务 API Key（切勿提交到仓库） |
| `baseUrl` | 对话接口地址，默认 `https://api.deepseek.com/chat/completions` |
| `model` | 模型名，默认 `deepseek-flash` |
| `school` | 学校名（用于校情题提示词），留空则不加 |
| `thinking` | 默认是否开启思考模式 |
| `reasoningEffort` | 思考强度：`low` / `high` / `max` |
| `webSearch` | 默认是否开启联网搜索（思考+联网为深度搜索，较慢） |
| `maxTokens` | 输出 token 上限 |
| `cache` | 是否启用缓存 |

请求里也可用 `thinking` / `search` 字段（字符串 `"true"` / `"false"`）覆盖默认值，OCS 端通过 `data` 传入即可。

## API

- `POST /ask` — 入参 `{ title, options, type, thinking?, search? }`，返回 `{ ok, answers, mode, searched, cached, ms }`
- `GET /health` — 健康检查与当前配置
- `GET /` — 自测页

`options` 为字符串（每行一个选项）。`mode` 为 `text` 时（判断题）`answers` 是单个裸词“对/错”。

## 常见问题

**判断题显示“无法选择，可能是题库答案错误”**

OCS 5.8.0 的判断分支不走 `splitAnswer`，直接用原始答案字符串做 `clearString` 全等比较。如果返回 `["A. 错"]`，会被清洗成 `a错`，永远匹配不上。本中继对判断题返回裸词“对/错”并在 `handler` 中以 `res.mode === 'text'` 分支直接交给 OCS，可避免该问题。

**OCS 报 `TypeError: Failed to fetch`**

先确认中继已启动（打开 http://127.0.0.1:8787/ 能出页面），再把题库配置的 `type` 改为 `GM_xmlhttpRequest`。

**回答被截断或为空**

联网模式下 DeepSeek 不允许带 `response_format`，模型可能输出非 JSON；中继会自动回退为不联网重试一次。若仍为空，查看 `relay.log` 中的 `ERROR` 行。

## 免责声明

本项目仅供个人学习与交流。使用自动化工具答题可能违反课程平台协议与学校的学术诚信要求，由此产生的后果由使用者自行承担。请勿将 API Key 提交到公开仓库。
