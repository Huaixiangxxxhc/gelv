# AI 工具与证据协议文档

本目录定义诗词格律工具中 AI 助手调用本地/联网工具、引用证据、隔离提示注入和返回错误时的统一协议。协议实现位于 `packages/contracts/ai/`。

## 文档索引

| 文档 | 内容 |
| --- | --- |
| [工具协议总览](工具协议总览.md) | 工具目录、参数/返回结构、请求与结果信封、BYOK 与凭据边界 |
| [证据引用与提示注入隔离](证据引用与提示注入隔离.md) | 证据字段、可信等级、联网内容不可信标记、引用区间和指令隔离规则 |
| [错误码与审计评测](错误码与审计评测.md) | 错误码表、无来源拒答、按需引用与审计要求 |
| [RAG 与 Prompt 工程](RAG与Prompt工程.md) | 内置词谱/韵表与在线语料检索、Prompt v5 结构、按需引用、客户端证据校验与测试覆盖 |

## 机器契约

- Schema：`packages/contracts/ai/schemas/*.schema.json`
- 样例：`packages/contracts/ai/samples/*.json`
- 样例索引：`packages/contracts/ai/samples/index.json`
- 校验器：`packages/contracts/ai/validate.mjs`

## 验证

```powershell
node packages/contracts/ai/validate.mjs
```

校验器从仓库根 `node_modules` 解析 Ajv，先注册全部 Schema 再编译，并按 `samples/index.json` 验证正例和负例；全部通过时退出码为 `0`。
