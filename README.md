<img src="assets/icon.svg" width="64" height="64" alt="">

# LangDoctor

一个 macOS 菜单栏小工具：在任意输入框里**连按三下空格**，用 Claude 把当前输入框的内容：

- 中文（或中英混杂）→ 翻译成地道的英文；
- 英文 → 修正语法、拼写、用词和不自然的表达（尽量少改，保持原语气）；
- 已经没问题的英文 → 不动。

替换后可以用 `⌘Z` 撤销。

## 安装

用 Homebrew：

```bash
brew install --cask baoyudu/tap/langdoctor
```

升级用 `brew upgrade --cask langdoctor`，卸载用 `brew uninstall --cask langdoctor`（加 `--zap` 会同时删除 `~/.config/langdoctor`）。

或者从源码构建（需要 macOS 13+ 和 Swift 工具链，只装 Command Line Tools 就够了）：

```bash
scripts/build-app.sh --install   # 构建 build/LangDoctor.app，复制到 /Applications 并启动
```

首次启动会自动打开设置窗口：

1. 「模型服务」里给默认的 Claude 填上 API Key，或者点「添加服务」接入其他服务。
2. 系统会请求**辅助功能**权限：到「系统设置 → 隐私与安全性 → 辅助功能」打开 LangDoctor，授权后几秒内自动生效。

> **重新构建后需要重新授权。** 没有开发者证书时 app 是 ad-hoc 签名，macOS 会把每次重新构建出来的 app 当成新 app。重新构建后，在「辅助功能」列表里把旧的 LangDoctor 删掉（`−`），再重新添加或打开。如果钥匙串里有 Apple Development 证书，构建脚本会自动用它签名，就不会有这个问题。也可以通过 `SIGN_IDENTITY="..."` 指定证书。

## 使用

在任意输入框打字，然后快速连按三下空格。输入框旁边会出现「正在处理…」，完成后整段文字会被替换。

- 菜单栏图标：启用/暂停、**切换模型服务**、复制上一次的原文或结果、打开设置（`⌘,`）。
- 处理期间如果你切换了应用或改动了输入框，结果不会写入（可以从菜单里复制）。
- 终端、代码编辑器、密码框、LangDoctor 自己的窗口里不会触发。

## 模型服务

可以添加多个服务，在菜单栏随时切换。每个服务包含：

| 项 | 说明 |
|---|---|
| 接口格式 | **Anthropic**（`POST /v1/messages`）或 **OpenAI 兼容**（`POST /chat/completions`） |
| Base URL | 如 `https://api.anthropic.com`、`https://api.deepseek.com/v1`、`http://localhost:11434/v1`。也可以直接粘贴完整的请求地址，会自动识别 |
| API Key | OpenAI 兼容格式可留空（Ollama、LM Studio 等本地服务） |
| 模型 | 手动输入，或点 ⟳ 从服务的 `/models` 接口拉取列表 |
| 思考强度 | 仅 Anthropic 格式。Claude 官方接口推荐 `low`；兼容服务如果不支持这个参数，选「不设置」 |

编辑页里的「测试」会发一句示例中文，显示返回结果和耗时。

内置的预设：Claude、OpenAI、DeepSeek、OpenRouter、Ollama、自定义。走 Anthropic 格式的第三方中转会同时带上 `x-api-key` 和 `Authorization: Bearer` 两种认证头。

## 设置

| 页面 | 内容 |
|---|---|
| 通用 | 启用、开机启动、三连空格开关与间隔、录制快捷键 |
| 模型服务 | 服务列表、当前服务、添加/编辑/复制/删除 |
| 写作偏好 | 追加给模型的额外要求、最多处理字数、不触发的应用 |
| 权限与关于 | 辅助功能权限状态、配置文件位置 |

所有设置保存在 `~/.config/langdoctor/config.json`（权限 600），修改后自动保存、立即生效。v0.1 的单服务配置会自动迁移。可以用环境变量 `LANGDOCTOR_CONFIG` 指定其他路径。

命令行测试当前服务（不启动界面）：

```bash
build/LangDoctor.app/Contents/MacOS/LangDoctor --rewrite "我明天可能会晚到一点"
```

网络：请求使用系统代理设置。

## 工作原理

- **触发**：`CGEventTap` 监听全局按键。第三下空格会被吞掉，前两下已经输入的空格会在处理时去掉。
- **读取**：`⌘A` + `⌘C` 读出输入框全部内容，读完马上恢复剪贴板，再按 `→` 取消选中（防止等待期间打字把整段覆盖掉）。
- **改写**：按当前服务的接口格式发请求。默认是 Claude（`claude-opus-5-5`，effort `low`），在官方接口上开启了拒答时的服务端自动 fallback（`fallbacks: "default"`）。本地模型输出的 `<think>…</think>` 会被去掉。
- **写回**：`⌘A` + `⌘V` 粘贴结果，然后恢复剪贴板。临时内容会标记为 transient，剪贴板管理器不会记录。
- **辅助功能 API**：只用来判断密码框、定位输入框（用于显示提示）、确认处理期间输入框没有变化。Electron 应用会自动打开 `AXManualAccessibility`。

代码结构：

```
Sources/LangDoctor/
  main.swift             入口（--rewrite 命令行测试，--snapshot 渲染设置页截图）
  AppDelegate.swift      菜单栏、权限、主流程
  AppState.swift         设置窗口和菜单共享的状态，自动保存
  KeyMonitor.swift       三连空格 / 快捷键检测
  TextBridge.swift       读写输入框、剪贴板、模拟按键
  LLMClient.swift        Anthropic / OpenAI 兼容两种格式的请求、模型列表、提示词
  HUD.swift              不抢焦点的浮动提示
  Config.swift           服务和配置的数据结构、读写与迁移
  UI/SettingsView.swift  设置窗口各页面
  UI/ProviderEditor.swift 添加/编辑服务
  UI/Components.swift    快捷键录制、徽章等组件
  UI/Logo.swift          Logo 几何形状：菜单栏图标、设置里的应用图标
```

## 图标

`assets/icon.svg` 由 `scripts/make-icon.py` 生成：深色圆角方形底上一个绿色对话气泡，里面是「• • ✦」，代表连按三下空格，最后一下把文字修好。构建时 `scripts/render-icon.swift` 用 AppKit 把它渲染成 `.icns`，保留透明圆角。菜单栏图标和设置窗口里的图标在 `UI/Logo.swift` 中用同一套坐标绘制；改图标时两处要一起改。

## 发布新版本

```bash
scripts/release.sh 0.3.0            # 只构建：build/LangDoctor-0.3.0.zip（通用二进制）和 build/langdoctor.rb
scripts/release.sh 0.3.0 --publish  # 另外打 tag、创建 GitHub Release、更新 baoyudu/homebrew-tap 里的 cask
```

`--publish` 要求工作区干净，并且已经用 `gh` 登录。zip 上传到 `RELEASE_REPO`（默认 `baoyudu/langdoctor`，必须是公开仓库，Homebrew 才能下载），cask 写入 `TAP_REPO`（默认 `baoyudu/homebrew-tap`）。cask 模板在 `packaging/langdoctor.rb.template`。

应用没有经过 Apple 公证，cask 安装后会去掉 quarantine 标记，所以首次打开不会被 Gatekeeper 拦截。

## 已知限制

- 替换是「全选 + 粘贴纯文本」，富文本编辑器（Notion、Slack 等）里原有的加粗、链接等格式会丢失。
- 在大文档编辑器（Pages、Notes 等）里 `⌘A` 会选中整篇文档，这时由 `maxChars` 兜底。
- 模拟的 `⌘A/⌘C/⌘V` 按 QWERTY 键位发送，Dvorak 等布局可能不工作。
