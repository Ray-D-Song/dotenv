# Markdown 与数学笔记

支持 Windows 终端（Rio）→ WSL2 / SSH Linux，以及 macOS 终端 → 本机 / 远程 Neovim。所有插件、parser、LaTeX 和图片转换工具都安装在 **运行 Neovim 的主机**；仅用于 SSH 连接的客户端不需要安装服务端工具链。终端客户端独立管理。

## 安装

支持 Debian/Ubuntu、Arch 系 Linux，以及 Intel / Apple Silicon macOS。使用普通用户运行；Linux 系统包安装时由脚本调用 sudo，macOS 使用已有 Homebrew 安装流程：

```sh
make install
# 新增 tree-sitter CLI 的 GitHub 下载也支持现有镜像选项
make proxy-install
```

安装现在包含 TeX Live、ImageMagick、Ghostscript、C 编译工具和固定版本的 tree-sitter CLI（Neovim 0.11 使用 0.25.10，Neovim 0.12 使用 0.26.10）。TeX Live 占用空间较多，但安装完成后公式编译不再临时联网下载宏包。`scripts/bootstrap.mjs` 在 Linux 和 macOS 都接入相同的 Markdown 依赖安装实现。若只需重试本次新增的依赖：

```sh
node scripts/markdown_deps.mjs
```

macOS 缺少图片/公式工具时通过 `brew install imagemagick ghostscript texlive` 补齐对应的缺失组件，不用 sudo 运行 brew。该 TeX Live formula 含完整宏包数据，安装体积较大。已有宏包齐全的 MacTeX/TeX Live 会复用；脚本识别 `/Library/TeX/texbin`，不会仅因它未出现在当前 PATH 而重复安装 TeX。

macOS 需要 Xcode Command Line Tools 的 clang。缺少时脚本停止并提示先运行 `xcode-select --install`，完成系统安装后重试。脚本识别 `/opt/homebrew/bin`、`/usr/local/bin`，将缺少的工具路径写入现有 shell 配置；固定版本的 tree-sitter 安装在 `~/.local/bin` 并优先于 Homebrew 的其他版本。Apple Silicon / Intel 分别下载对应的 macOS 二进制。

支持稳定版 **Neovim 0.11.x 和 0.12.x**。根据 Neovim 版本选择固定提交的 nvim-treesitter：0.11 使用旧 `master` API，0.12 使用新 `main` API 和 Neovim 内置高亮。安装检查拒绝其他版本。`make update-nvim` 仍下载上游最新版本，升级前检查其版本。

首次启动 Neovim 后执行：

```vim
:Lazy restore
:TSInstall markdown markdown_inline latex html
:checkhealth snacks
```

更新已有配置时，先 `:Lazy restore`，重启 Neovim，再安装 parser。0.12 首次启动会自动异步安装这四个 parser；安装期间可能暂时显示源码，完成后重新打开文件。0.11 如需同步安装可使用 `:TSInstallSync`。

新插件和构建工具需要联网下载；`--proxy` 仅处理仓库安装脚本中的 GitHub 文件下载，不修改 Lazy/Git 的全局网络配置。第一次 parser 安装后，日常查看本地笔记不需要联网。

Snacks 的公式编译使用 TeX Live 的 **XeLaTeX**，配合 `unicode-math` 和 `xeCJK` 支持 Unicode 撇号 `′` / `″` / `‴`、数学符号和中文说明，不需要改写笔记源码。macOS 优先使用苹方，Linux 使用 Noto Serif CJK SC，并提供 TeX Live Fandol 字体回退。Linux 安装同时包含 XeTeX、中文宏包和 Noto CJK 字体；已有安装升级时重跑 `node scripts/markdown_deps.mjs`。

TeX 自带的数学字体和中文回退字体按 `latinmodern-math.otf`、`FandolSong-Regular.otf` 文件名加载，由 TeX 的 kpathsea 查找，不要求在 macOS Font Book / 系统字体目录中注册这些字体。安装检查也会确认这两个字体文件存在。

安装检查与 Neovim 共用 `nvim/latex/math.tex` 模板，并实际编译带中文和 Unicode 撇号的公式，检查缺字警告。独立 `$$` 块会补充跨 Markdown 节点识别，避免公式中独占一行的 `=` 被当成标题而漏掉公式；代码块内的示例与未闭合公式保持源码。

安装脚本实际编译测试公式并把 PDF 转成 PNG，失败时返回非零状态。如果 ImageMagick 的策略禁止读取 PDF，脚本只在当前用户配置中补充 PDF **读取**许可，保留其他规则，备份已有文件为 `policy.xml.dotenv-backup`；不改系统策略。修复后再次转换，仍失败时恢复原配置。

## 使用

打开 `.md` 文件默认预览标题、列表、表格、代码块、`$$…$$` 公式和本地 PNG/JPEG/GIF/WebP 图片。公式由 Snacks 处理，render-markdown 的文字公式转换已关闭，避免重复显示。独立公式使用 `\fontsize{9}{11}`（9pt），比原先的 `normalsize`（12pt）缩小约 25%，并增加字重（`FakeBold=1.6`），提高小字号下的可读性；行内公式继续使用 `normalsize`、`FakeBold=1.2` 和固定单行缩放。生成时预留足够页面宽度，再按终端窗口缩放，避免长分式先被 PDF 裁掉。移动光标或进入插入模式都不会自动退出预览；渲染只改变视图，不改文件。

行内 `$…$` 使用紧凑数学样式和共同的基线留白，保留 PNG 画布边界，再按图片真实宽高比放入一个终端行；去掉额外的 1pt 页边距，比原先放大约 15%。不再按整数行数分别压缩，也不额外增加图片列数。行内 `\dfrac` 按 `\tfrac` 预览，避免 `0/0` 变成锚点图标并落到正文下方；源码保持原样，独立 `$$…$$` 中的 `\dfrac` 仍使用展示样式。复杂多层分式、矩阵和高大的积分式建议使用独立公式，避免挤入一行后变小。[行内公式验收](../examples/markdown-inline-math.md) 覆盖短变量、上下标、长公式、同一行多个分式及中文自动换行。

- 在 Markdown 的 normal 模式下直接按 `tp`（不加空格或冒号），切换当前缓冲区的预览 / 源码视图。源码视图中照常按 `i` 编辑，完成后按 `Esc`、`tp` 返回预览；`:MarkdownRenderToggle` 也可切换。
- 编译失败时保留公式源码，通知只显示真正错误及 `.log` / `.tex` 路径。修正公式或安装依赖后执行 `:MarkdownRenderRetry` 重试可见公式；编辑公式会生成新的缓存键，不必删除整个缓存目录。
- `:RenderMarkdown` 系列命令仅控制 Markdown 装饰；要同步切换请用上面的命令。
- [验收笔记](../examples/markdown-math.md) 包含原始的 9 个公式、表格和本地图片，末尾“那么：”未补写结论。
- [Unicode 与中文验收](../examples/markdown-unicode.md) 覆盖带 `′` 的曲线公式、中文 cases 说明和 Unicode 数学符号。

Snacks 当前上游尚未内置 Rio 识别；本仓库将 Rio 识别、数据流传输和文档开关集中封装，并随插件锁文件固定版本。没有使用全局 `TERM` 伪装。无图片支持的终端继续显示 Markdown 排版和 LaTeX 源码，不强制发图，不自动打开浏览器。

本集成不安装 Mermaid、视频或 Typst 工具，相关 health 提示不影响 Markdown/LaTeX。远程 Linux 没有 `kitty`、`wezterm` 或 `ghostty` 客户端程序也是正常的；判断图片能力看终端检测和 placeholders 结果，而不是服务器能否找到客户端可执行文件。

macOS 本机使用同一套渲染和开关。图片公式需要 Rio、Kitty 或 Ghostty 等具备相应 placeholders 支持的终端；macOS Terminal.app / Alacritty 不满足该要求时继续显示公式源码。默认安装流程不会替换你的终端客户端。

## WSL2、SSH 与 tmux

图片统一以数据流传输，Windows 不需要访问 Linux 缓存路径，也不需要共享目录或开启 X11 转发。Rio 的版本与配置由 Windows 客户端独立管理；需要支持 Kitty graphics 的 Unicode placeholders。Windows Rio 推荐使用新版完整 MSI/ZIP，保留随包提供的 ConPTY 文件。

tmux 需要 3.3 或更新版本，配置包含 `allow-passthrough on`。更新已有会话：

```sh
tmux source-file ~/.tmux.conf
tmux show -gv allow-passthrough
```

WSL2 鼠标划线复制使用 `iconv -f UTF-8 -t UTF-16LE | clip.exe`，避免中文和 `✓` 等符号被 Windows 按本地代码页误解码。更新 `tmux.conf` 后同样执行上面的 `source-file`，已有会话即可生效。

旧版 tmux 会忽略该配置；请升级或先绕开 tmux 使用。SSH 时使用带终端的交互会话，避免丢失终端响应。WezTerm 缺少本集成需要的 placeholders，默认保留公式源码。

## 检查与排障

1. Linux / macOS 编译转换：`node scripts/markdown_deps.mjs --check`。检查 Neovim、宏包、工具版本和实际 PNG；该命令不安装软件、不修改策略。
2. Neovim：`:checkhealth nvim-treesitter`、`:checkhealth snacks`。确认四个 parser 已安装、终端正确识别为 Rio / Kitty / Ghostty 并支持 placeholders。公式转换错误会显示通知。
3. 图片诊断：`:lua print(vim.inspect(Snacks.image.terminal.env()))`；`remote = true` 是预期行为，表示使用数据流，与是否通过 SSH 登录无关。
4. 先在 Rio → WSL2 或直接 SSH 的 Neovim 打开验收笔记，再加入 tmux。直连成功但 tmux 失败时检查版本和 passthrough；只显示源码时先检查终端检测、工具和 parser，不要设置全局强制显示。
5. PDF 策略问题使用 `magick -list policy`（IM6 用 `convert -list policy`）定位；脚本无法覆盖管理员策略时会报错，不会修改系统策略。
6. 编译错误看通知提供的 `.log` 文件末尾，例如 `tail -n 80 ~/.cache/nvim/snacks/image/<name>.log`。`Shell escape disabled` 是预期警告；真正失败原因通常从 `!` 开始。旧 `pdflatex` 缓存报 `Unicode character … not set up` 时，更新配置、检查 XeLaTeX 依赖后重启 Neovim。
7. `make install` / 独立安装检查编译失败时会输出真正的 TeX 错误，保留失败检查的临时 `.log` 与 `.tex` 并给出路径，避免只显示命令失败。若旧模板报 `Latin Modern Math cannot be found`，更新到按 `.otf` 文件加载的模板后重试；可用 `kpsewhich latinmodern-math.otf` 和 `kpsewhich FandolSong-Regular.otf` 检查 TeX 文件查找。
8. 图片已成功编译、源码隐藏但公式空白时，Neovim 0.11 的非阻塞 stdout 可能让 Snacks 的 stdio 写入遇到 `EAGAIN` 后丢失图片数据。本集成使用 Neovim 自带的输出通道保留完整控制序列；更新配置后重启 Neovim。Markdown 在插入模式也保持渲染，避免关闭 conceal 后源码与图片占位字符重叠；需要编辑时在 normal 模式按 `tp` 切换源码视图。

## 验收

分别在 macOS 本机、WSL2、SSH 和 tmux 中检查：9 个公式（复杂分式、极限、导数、外框）和图片完整显示，源码可编辑；上下滚动、分屏、缩放、明暗主题切换和反复切换渲染后没有残留；保存前后源码不因渲染改变。

Linux 端的自动检查不代表已经通过 macOS 原生或 Windows Rio 端到端验收。原笔记的数学说明按原文保留，未补充洛必达法则的适用条件。

开发验证：`node --test tests/markdown_deps.test.mjs`；已安装 TeX/ImageMagick 时加 `DOTENV_INTEGRATION_TESTS=1`，验证真实 PDF 禁读和用户策略修复。`nvim --headless -u NONE -l tests/markdown_config.lua` 检查两个版本的 parser API 分派和高亮范围。Neovim 集成检查：将 lazy.nvim 和四个依赖插件按锁文件版本检出到独立目录（目录名使用仓库名），然后在仓库根目录运行：

```sh
DOTENV_TEST_PLUGIN_ROOT=/path/to/test-plugins nvim --headless -u tests/minimal_init.lua \
  "+lua require('nvim-treesitter').install({'markdown', 'markdown_inline', 'latex', 'html'}):wait(300000)" '+qa!'
DOTENV_TEST_PLUGIN_ROOT=/path/to/test-plugins nvim --headless -u tests/minimal_init.lua -l tests/markdown.lua
DOTENV_TEST_PLUGIN_ROOT=/path/to/test-plugins nvim --headless -u tests/minimal_init.lua -l tests/markdown_inline.lua
DOTENV_TEST_PLUGIN_ROOT=/path/to/test-plugins python3 tests/markdown_terminal.py
```

上面的同步安装命令用于 0.12；在 0.11 上改用 `'+TSInstallSync markdown markdown_inline latex html' '+qa!'`，并将旧 API 的锁定提交检出到 `nvim-treesitter-legacy` 目录。两个 API 使用独立的插件名和锁文件条目，避免 `:Lazy restore` 混用版本。

测试时建议将 `XDG_CONFIG_HOME`、`XDG_DATA_HOME`、`XDG_STATE_HOME`、`XDG_CACHE_HOME` 指向临时目录，避免影响日常 Neovim 状态。测试会编译原始 9 个公式和新增 3 个 Unicode/中文公式，校验缺字警告、图片传输字节、代码块排除、失败恢复及开关不修改源码；它不验证 Windows 客户端的最终像素显示。

终端写入回归检查使用独立 PTY 和 Neovim 进程，验证非阻塞输出下 32 条图片控制序列完整、有序，并覆盖 tmux 透传包装；不连接日常终端会话。
