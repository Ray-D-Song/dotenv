# dotenv

Markdown 与 LaTeX 图片公式现已集成到 Linux 和 macOS 的 `make install`：支持 Windows Rio 连接 WSL2/远程 Linux，也支持 macOS 本机 Neovim。详见 [安装、使用与排障](docs/markdown.md)。终端客户端独立管理。

安装配置和依赖：`make install`。使用 GitHub 下载镜像：

```sh
make proxy-install
make update-nvim PROXY=1
```

直接运行安装脚本时也可以传入 `--proxy`，例如 `node scripts/install_deps.mjs --proxy`、`node scripts/download_nerd_font.mjs --proxy` 或 `node scripts/bootstrap.mjs --proxy`。

GitHub 和 GitHub Raw 文件使用 ghfast.top；通过 mise 安装 Zig 时使用 zig.vortan.dev 社区镜像。系统包管理器、Homebrew、mise 的其他下载及其他来源仍使用各自配置的源。镜像是第三方服务，下载的文件由其转发。
