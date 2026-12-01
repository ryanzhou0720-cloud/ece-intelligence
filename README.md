# ECE Intelligence

静态报告门户：无需服务器、构建工具或 API key。

## 部署
上传本目录中的 `index.html`、`manifest.json`、`reports/` 到仓库根目录（保留路径）。GitHub Settings → Pages → Deploy from a branch → main → /(root) → Save。

## 每日发布
1. 将完整自包含 HTML 报告写入 `reports/YYYY-MM-DD.html`。
2. 在 `manifest.json` 的数组中新增对应记录（date、title、summary、count、tags、path、edition）；若日期已存在则更新该记录。保持旧记录。
3. 提交到 main，检查部署状态。首页会根据日期自动选取最新一期。

初始报告是此前的 2026-12-01 邮件试送版（V1），并未在搭建时重新核实。后续报告使用 V2 格式。此站点为公开网站，勿上传私人资料、邮箱、凭据。
