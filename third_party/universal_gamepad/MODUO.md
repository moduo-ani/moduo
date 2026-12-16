# universal_gamepad（摩多带的一份）

- 来源：https://github.com/makabaka11/universal_gamepad ，提交 `26e2c8a845a68c221f6ecb3876d1caa490a0f997`（1.5.8，原作 edde746）。
  原来是 git 依赖，那个分支可能消失，所以拷进仓库。
- 许可证：GPL-3.0（见本目录 `LICENSE`）。Windows 上静态链接 SDL3 3.2.8（Zlib 许可证）。
- 摩多的改动：只有 `windows/CMakeLists.txt` 下载 SDL3 那一段——加了源码包的 SHA-256 校验，环境变量 `MODUO_SDL3_ZIP`
  指到本机的 `SDL3-3.2.8.zip` 时不联网。去掉了 `.github/`。其余原样。
