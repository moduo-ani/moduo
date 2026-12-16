# 摩多服务（/v1）的样本

从本机起的服务端（`moduo-server`，2026-11-10 的完整库，只听 127.0.0.1）录下来的返回，测试里由进程内的假 `/v1` 回放，不连任何服务器：

- `search.json`：`POST /v1/search`（葬送的芙莉莲）
- `subject-400602.json`、`episodes-400602.json`（`type=all`）
- `calendar.json`、`browse-2026-10-tv.json`、`meta.json`

本机服务端录的时候没有补封面，`poster` 是手工填的样例地址（`p/<id>/<12 位十六进制>`），只为测地址换算。

资料来自 Bangumi 番组计划（https://bgm.tv/ ），CC BY-SA 3.0；站点 id 来自 bangumi-data，CC BY 4.0。

`endpoints-moduo-2026.json`：`https://api.moduo.tv/v1/meta` 里的签名地址表（key id `moduo-2026`，版本 1），测内置公钥验得过。

`test-only-ed25519.seed` / `.pub`：**仅测试用**的 Ed25519 密钥（和服务端仓库 `test/fixtures/keys/` 里的是同一把），只用来测地址表的签名和验签。私钥公开在仓库里，正式构建绝不信任这把公钥。
