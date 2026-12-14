# Emacs 配置说明

这套配置按“能力分层”拆成了多个小文件：`init.el` 只负责定义路径和加载顺序，
具体设置按主题放在 `lisp/` 下的模块里。改配置时先想清楚改的是哪一类，
再打开对应文件，不必在 1000 行的大文件里翻找。

## 在新机器安装

需要 Emacs 31、Git、Python 3.11 或以上及可访问软件源的网络。首次启动会安装 Emacs 包，可能需要一些时间；已经存在的 `~/.emacs.d` 请先备份。

```sh
git clone https://github.com/gtravs/my_emacs.git ~/.emacs.d
bash ~/.emacs.d/scripts/setup-lsp-bridge.sh
```

在 GUI 中启动 Emacs，或运行 `emacs -nw` 使用终端版。运行 `M-x my/lsp-doctor` 检查环境；补全和跳转还需要按语言安装对应服务器（如 clangd、rust-analyzer）。`C-c s p` 使用 ripgrep，需要安装 `rg`。GUI 首选 Iosevka 字体，缺少时使用备用字体；字体本身需在新机器安装。Codex 和 DeepSeek 功能分别需要相应程序或凭据。

默认直连网络；需要 HTTP 代理时，可在启动 Emacs 前设置 `EMACS_HTTP_PROXY`（如 `http://127.0.0.1:7897`）。启动时会优先使用已安装的 fish 获取环境变量，否则使用默认 shell。

### Ghostty 和 tmux 中的快捷键

将 `extras/ghostty-emacs.conf` 的内容加入 Ghostty 配置，然后按 `Cmd-Shift-,` 重载。若使用 tmux，先检查 `User0`–`User6` 没有被其他配置占用，再在 `~/.tmux.conf` 加入：

```tmux
source-file ~/.emacs.d/extras/tmux-emacs.conf
```

执行 `tmux source-file ~/.tmux.conf`，然后重新加载 Emacs 的 `lisp/core/init-editing.el`。这些专用按键序列针对 Ghostty 配置；其他终端需要自行配置等价序列。macOS 中文输入法可能先拦截 `Option-Shift-E`，这不由 Emacs 控制。

## 内嵌浏览器、Markdown 和搜索

图形版 macOS 使用 EGFX 内嵌浏览器；`C-c b e` 打开浏览器，`C-c b s` 搜索，`C-c b w` 打开网址，`C-c b o` 打开本地文件；`C-c b m` 查看系统监控。终端内嵌搜索使用 EWW。EGFX 的访问历史默认关闭。各包通过 `use-package` 从配置的软件源安装；浏览器与监控需要 EGFX 原生模块，可运行 `M-x egfx-install-native` 分别安装 `egfx` 和 `egfx-browser`。若官方预编译文件校验失败，请不要跳过校验，可参照上游文档从源码编译。 本机针对 egfx-browser 0.7.3 的网页焦点与窗口切换修复保存在 `scripts/egfx-browser-focus.patch`；该补丁需要对匹配版本的源码应用并重新编译，更新插件后应先核对兼容性。

Markdown 使用 ETAF：打开本地 Markdown 文件会自动开启右侧实时预览；`C-c m p` 手动切换预览，`C-c m r` 在当前窗口阅读。编辑与预览同时打开时，`C-q` 会收起二者并保留源缓冲区；`C-S-q` / `C-c q` 关闭缓冲区并保留未保存内容确认。Mermaid 和公式的原生模块可按 ETAF 官方指南安装。

`C-c s f` 搜索文件名与 `.md` 等后缀，`C-u C-c s f` 可选择搜索目录；macOS 的搜索范围受 Spotlight 索引影响。`C-c s p` 使用 ripgrep 搜索项目内容。`C-c SPC` 打开统一启动器，也可用中文搜索“快捷键手册”。

`C-c h h` 打开中文快捷键手册，`C-c h s` 搜索手册，`C-c h a` 查询当前快捷键，`C-c h c` 搜索 Emacs 命令。`C-x 2` / `C-x 3` 分屏并优先显示最近的其他缓冲区。

## 目录结构

```
~/.emacs.d/
├── init.el                 入口：路径、加载顺序、Custom
├── lisp/
│   ├── core/               基础能力
│   │   ├── init-env.el         包管理、PATH、代理、备份、GC
│   │   ├── init-editing.el     编辑习惯、窗口、通用快捷键
│   │   ├── init-completion.el  Vertico / Consult / YASnippet
│   │   ├── init-project.el     内置 project.el
│   │   ├── init-dired.el       Dired 预览与文件管理
│   │   ├── init-shell.el       Eshell、终端、异步命令、工作入口
│   │   └── init-ui.el          字体、主题、模式行、标签栏
│   ├── lang/               语言
│   │   ├── init-python.el      Python
│   │   ├── init-rust.el        Rust
│   │   ├── init-cc.el          C / C++
│   │   ├── init-go.el          Go
│   │   ├── init-web.el         JS / TS / Vue
│   │   └── init-markdown.el    Markdown
│   ├── tools/              工具集成
│   │   ├── init-lsp.el         LSP 客户端编排（重点）
│   │   ├── init-flycheck.el    非 LSP 缓冲区的语法检查
│   │   ├── init-debug.el       dap-mode
│   │   ├── init-git.el         Magit
│   │   ├── init-browse.el      Chrome
│   │   ├── init-codex.el       C-c a c 咨询 Codex
│   │   └── init-deepseek.el    C-c d c 咨询 DeepSeek
│   └── local/              个人设置（默认不入库）
│       ├── custom.el           M-x customize 写入的设置
│       └── init-local.el       你自己的私有覆盖（需自行创建）
├── site-lisp/lsp-bridge/   第三方源码（不入库，见下方安装）
├── scripts/
│   └── setup-lsp-bridge.sh  一键安装 lsp-bridge + Python 虚拟环境
└── var/                    备份、缓存、lsp-bridge 虚拟环境
```

## 加载顺序

`init.el` 中的顺序有依赖关系，改动前请注意：

1. `init-env`：先有包管理，后面才能用 `use-package`
2. `init-editing` / `init-completion`：编辑与补全习惯
3. `init-project` / `init-dired` / `init-shell`：工作流
4. `init-ui`：主题最后加载，避免被覆盖
5. `init-lsp` → 语言模块 → 工具模块
6. `lisp/local/init-local.el` → `lisp/local/custom.el`

## LSP：默认 lsp-bridge，随时切 Eglot

同一个缓冲区同一时刻只跑一个客户端，避免补全、诊断、重命名互相打架。

- **默认 lsp-bridge**：请求在独立 Python 进程里异步执行，补全快、不卡 Emacs。
- **Eglot 按需切换**：个别项目想用官方内置客户端时，在当前缓冲区切换即可。
- lsp-mode 已停用；旧配置仍在 git 历史里，需要时可回退。

### 快捷键（`C-c l` 前缀，两个客户端共用，自动分发）

| 按键 | 功能 | 按键 | 功能 |
| --- | --- | --- | --- |
| `C-c l g` | 跳转定义 | `C-c l f` | 查找引用 |
| `C-c l i` | 查找实现 | `C-c l r` | 重命名 |
| `C-c l a` | 代码动作 | `C-c l d` | 查看文档 |
| `C-c l n` | 下一个诊断 | `C-c l p` | 上一个诊断 |
| `C-c l m` | 当前文件符号 | `C-c l F` | 格式化 |

| 按键 | 功能 |
| --- | --- |
| `C-c l t` | 当前缓冲区在 lsp-bridge / Eglot 之间切换 |
| `C-c l e` | 当前缓冲区改用 Eglot |
| `C-c l b` | 当前缓冲区改回 lsp-bridge |
| `C-c l D` | 切换全局默认客户端（之后打开的缓冲区生效） |
| `C-c l R` | 重启客户端并重连已打开的文件 |
| `C-c l ?` | 查看状态；`M-x my/lsp-doctor` 生成自检报告 |

### 安装 / 升级 lsp-bridge

```sh
cd ~/.emacs.d
bash scripts/setup-lsp-bridge.sh
```

脚本会：

1. 把 lsp-bridge 克隆到 `site-lisp/lsp-bridge`（已存在则跳过）；
2. 用 Python 3.11+ 创建 `var/lsp-bridge-venv`；
3. 安装 `epc orjson packaging sexpdata six setuptools paramiko rapidfuzz watchdog`。

升级：`git -C site-lisp/lsp-bridge pull`，然后 `M-x my/lsp-restart-clients`。

lsp-bridge 以**源码**方式加载，不要字节编译或手动 native-compile 它。

### 语言服务器

lsp-bridge 会按文件类型自动找对应程序，本机已装好：
`pyright-langserver`、`rust-analyzer`、`clangd`、`gopls`、`typescript-language-server`。

`M-x my/lsp-doctor` 会把解释器、依赖、语言服务器逐个列出来，缺什么装什么。

## DeepSeek：`C-c d c`

- `C-c d c`：选中代码 → 输入问题 → 在 `*DeepSeek 咨询*` 里流式查看回答
- `C-u C-c d c`：不选代码，直接咨询整个缓冲区
- `C-c C-c`：在同一缓冲区继续追问（自动带上上下文）

默认走 DeepSeek 官方 API（`https://api.deepseek.com`，流式返回），只差一个 API Key。
任选一种方式配置一次即可：

1. `M-x my/deepseek-set-api-key`（写入 `~/.config/deepseek/api-key`，权限 600）
2. 在 shell 里 `export DEEPSEEK_API_KEY=...` 后重启 Emacs
3. 在 `lisp/local/init-local.el` 里 `(setq my/deepseek-api-key "...")`

换端点或模型（例如火山方舟等其他 OpenAI 兼容服务）：

```elisp
(setq my/deepseek-api-url "https://你的端点/v1/chat/completions"
      my/deepseek-model   "deepseek-chat")
```

想改用 DeepSeek Harness 的无头模式（能读项目文件、可做工具调用）：

```elisp
(setq my/deepseek-backend 'dsh)
```

它同样使用上面的 API Key，并以只读权限运行（`--permission-mode read-only`）。

Codex 的 `C-c a c` 保持原样（需要本机安装 codex）。

## 新增语言 / 工具

新增语言：复制一份 `lisp/lang/init-python.el` 为 `init-kotlin.el`，改掉 mode 与缩进，
然后在 `init.el` 的语言模块区加一行：

```elisp
(require 'init-kotlin)
```

新增工具：放到 `lisp/tools/`，同样加一行 `(require ...)`。
如果它依赖别的模块，请在文件头部注释里写清楚“依赖谁、为什么”。

个人机器专属设置（密钥、路径）写到 `lisp/local/init-local.el`，
该目录已被 `.gitignore` 忽略。

## 外观

- 主题：`my-mellow`（按 Ghostty Mellow 色板制作，见 `lisp/core/my-mellow-theme.el`），
  图形版与 `emacs -nw` 共用同一套配色。
- 空白工作区：没有打开文件时显示小熊（`lisp/core/init-bear.el`）；
  `M-x my/bear-show` 可随时查看。终端/无 SVG 支持时自动退化为字符小熊。
- `C-c r`：重载单个配置模块，修改后不必重启 Emacs。

## 性能

- 原生编译：不报告第三方包的 `native-compiler` 告警（缺少可选依赖时必然出现），
  并把并发限制为 2，避免首次启动或更新包时抢占 CPU 造成卡顿。
  编译输出仍保留在 `*Async-native-compile-log*`。
- macOS 关闭字体缓存压缩（`inhibit-compacting-font-caches`），减少周期性输入卡顿。
- 超长行自动进入 `so-long-mode`（压缩后的 JS、日志文件）。
- 超过 800KB 的文件不启用 lsp-bridge，避免巨型文件拖住语言服务器。
- LSP 缓冲区自动关闭 Flycheck / Company：补全由 lsp-bridge 的 acm 接管，
  诊断由 lsp-bridge 自己渲染，避免同一份工作做两遍。

如果仍然觉得卡顿，用 Emacs 自带分析器定位：

1. `M-x profiler-start RET cpu RET`
2. 复现卡顿约 10 秒
3. `M-x profiler-report`

报告里占用最高的几项就是瓶颈；把它发给我可以继续针对性优化。

## 排错

| 现象 | 处理 |
| --- | --- |
| 没有补全 | `M-x my/lsp-status` 看客户端状态；`C-c l R` 重启；看 `*lsp-bridge*` 缓冲区 |
| 启动报错 | `emacs --debug-init` |
| lsp-bridge 启动失败 | `M-x my/lsp-doctor`；确认 `var/lsp-bridge-venv/bin/python3` 存在 |
| 想临时用 Eglot | `C-c l e`；切回 `C-c l b` |
| 想回退整套配置 | `git log` 找到 `backup: before lsp-bridge + modularize` 提交 |

## 回滚

拆分前的工作区状态已单独提交，随时可以：

```sh
cd ~/.emacs.d
git log --oneline
git checkout <旧提交> -- init.el lisp/
```
