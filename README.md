# LazyVim 个性化配置

一套基于 LazyVim 的个性化 Neovim 配置。

## 功能

- Gruber Darker 主题、亮黄色块光标和四格缩进。
- 用空格 + e 打开文件树，文件名按自然顺序排列。Shift + H/L 在当前工作区内切换文件。
- 用 `:Run` 编译或运行当前的 C、C++、Java 或 Python 单文件，在 Neovim 的全窗口终端查看输出。
- 支持多光标编辑，以及由语言服务器提供的补全与自动导入。

## 在 Windows 上使用

安装 Neovim 0.12 或更新版本及 Git，将它们加入 PATH。在仓库目录运行 `.\Start-LazyVim.cmd`，也可以在命令后加上要打开的文件路径。建议把仓库放在较短的路径下，避免 Windows 路径长度限制。首次启动需要联网下载插件。文件搜索建议安装 `ripgrep` 和 `fd`。文件树图标可用终端里的 Nerd Font 显示。

配置位于 `config/nvim`。启动脚本会在仓库目录内创建独立的 `data`、`state` 和 `cache` 目录。

### 可选工具

- **Tree-sitter 语法高亮** · 安装 tree-sitter CLI 0.26.1 或更新版本及 C 编译器，确认 PATH 中有 curl 和 tar。
- **Python、JavaScript、TypeScript、React 和 Vue 补全** · 安装 Node.js 22.22.2 或更新版本，在仓库目录运行 `npm.cmd ci --prefix tools/language-servers`。
- **C/C++ 补全** · 把 clangd 加入 PATH，或放到 `tools/clangd/23.1.0/bin/clangd.exe`。项目可通过 `compile_commands.json` 提供编译参数。使用 MinGW 且需要补充头文件路径时，把 `tools/clangd/mingw.example.json` 复制为同目录的 `mingw.json`，填写本机的编译器及头文件路径。
- **Java 补全** · 把 JDK 21 或更新版本加入 PATH，将 Eclipse JDT LS 1.63.0 解压到 `tools/jdtls/1.63.0`，该目录下应直接包含 `plugins` 和 `config_win`。
- **运行代码** · 根据语言将 `python`（或 Windows 的 `py` 启动器）、`gcc` / `g++`、`java` / `javac` 加入 PATH。

没有安装对应语言服务器时，仍可打开和编辑文件。
