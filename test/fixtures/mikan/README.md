# 蜜柑计划页面样本

2026-11-14 取的公开页面，不登录、通用客户端名。取的过程和每次的状态码在 `../samples-log.json`。

- `home.html`：首页（当季）。
- `coverflow-2026-autumn.html`、`coverflow-2026-summer.html`：`BangumiCoverFlowByDayOfWeek`（带 `X-Requested-With`）。
- `bangumi-multi-4061.html`：9 个字幕组，有「显示更多」。
- `bangumi-old-641.html`：2016 年的老番，18 个组。
- `bangumi-single-4121.html`：3 个组（本想取只有一个组的）。
- `bangumi-empty-4128.html`：1 个组（本想取没有字幕组的；没有组的情形用测试里改出来的样本）。
- `bangumi-long-3141.html`：调研时是芙莉莲，这次返回 404（蜜柑自己的 404 页）。
- 不存在的 id（999999）返回 200 和首页一样的内容，没有单独存。
- `expand-4061-382.html`：`ExpandEpisodeTable`。
- `search-hits.html`：搜「葬送的芙莉莲」，在番剧卡片列表之后截断。`search-none.html`：没有结果。
- `rss-4061-382.xml`、`rss-4121-370.xml`：按组的 RSS；`rss-4061.xml`：按番的 RSS。
