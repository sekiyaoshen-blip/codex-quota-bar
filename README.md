# codex-quota-bar

在 macOS 菜单栏查看 OpenAI 和 Gemini 的官方剩余额度。

## 查看额度

- 菜单栏显示 OpenAI 的剩余百分比和可用重置次数。例如 `93%·↻0` 表示当前额度剩余 93%，可用重置次数为 0。
- 点击菜单栏可查看 OpenAI 的 5 小时和每周额度、重置倒计时，也可打开 Codex 用量页面。如果账号只返回每周额度，应用只显示这一项。读取失败时，菜单栏会显示警告，已有的额度会标明“上次数据”。
- 安装并登录 agy 后，菜单还会显示 Gemini 的 5 小时和每周剩余额度及重置时间。应用在后台运行 `agy usage`，只读取 Gemini 模型组。查询失败时保留上次结果，一分钟后重试。
- 菜单保留 [Tibo 的 X 主页](https://x.com/thsottiaux) 和喝水提醒。提醒可选每 60、90 或 120 分钟一次，开启后显示 30 秒置顶倒计时。

## 安装与更新

需要配备 Apple Silicon 芯片的 Mac、macOS 13 或更高版本、已登录的 ChatGPT/Codex，以及 Xcode Command Line Tools。

在终端运行：

```bash
/usr/bin/curl -fsSL https://raw.githubusercontent.com/sekiyaoshen-blip/codex-quota-bar/main/install | /bin/bash
```

应用会安装到 `~/Library/Application Support/codex-quota-bar/`，不会在 `/Applications` 中留下应用图标。重复运行同一命令即可更新；安装后新开终端即可使用 `codex-quota-bar` 或 `codex-bar`。

应用跟随 ChatGPT 或 Codex 自动启动，每小时检查一次 GitHub 更新。下载或安装失败后会在下一小时重试。

## 手动构建

```bash
git clone https://github.com/sekiyaoshen-blip/codex-quota-bar.git
cd codex-quota-bar
./scripts/build.sh
```

构建结果位于 `dist/codex-quota-bar.app` 和 `dist/codex-quota-bar.zip`。

## 卸载

```bash
./scripts/autostart-off.sh
```

然后删除 `~/Library/Application Support/codex-quota-bar/`。

## License

[MIT](LICENSE)
