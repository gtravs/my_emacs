;;; init.el --- Emacs 配置入口 -*- lexical-binding: t -*-

;;; Commentary:

;; 这个文件只做三件事：
;;   1. 定义配置根目录，注册模块搜索路径；
;;   2. 按固定顺序加载模块；
;;   3. 最后加载本地私有配置（lisp/local/）与 Custom 设置。
;;
;; 目录结构：
;;   lisp/core/   基础能力：环境、编辑、补全、项目、Dired、Shell、外观
;;   lisp/lang/   语言模块：Python、Rust、C/C++、Go、Web、Markdown
;;   lisp/tools/  工具集成：LSP 客户端、Flycheck、调试、Git、Codex、DeepSeek、浏览器
;;   lisp/local/  个人覆盖与 Custom（init-local.el / custom.el，默认不入库）
;;   site-lisp/   第三方源码（lsp-bridge，见 scripts/setup-lsp-bridge.sh）
;;   var/         运行期数据：备份、缓存、lsp-bridge 虚拟环境
;;
;; 新增语言：复制 lisp/lang/init-python.el 改名后修改，再在下方加一行 (require ...)。
;; 新增工具：放到 lisp/tools/，同样在下方加一行，并写清加载顺序依赖。

;;; Code:

;; 配置根目录：支持 ~/.emacs.d，也支持任意路径（例如 ~/.config/emacs）。
(defvar my/emacs-dir
  (file-name-as-directory
   (or (and load-file-name (file-name-directory load-file-name))
       user-emacs-directory))
  "本配置的根目录。")

(dolist (dir '("lisp" "lisp/core" "lisp/lang" "lisp/tools" "lisp/local"))
  (add-to-list 'load-path (expand-file-name dir my/emacs-dir)))

;; 第三方源码：lsp-bridge 以源码方式加载，不要字节编译它。
(add-to-list 'load-path (expand-file-name "site-lisp/lsp-bridge" my/emacs-dir))

;; Custom 设置写到独立文件，保持 init.el 干净（M-x customize 也会写到这里）。
(setq custom-file (expand-file-name "lisp/local/custom.el" my/emacs-dir))

;; ---------------------------------------------------------------------------
;; 加载顺序：先能力，再交互，最后外观与语言。
;; 顺序有依赖的地方已在各模块头部注明。
;; ---------------------------------------------------------------------------

;; 基础能力
(require 'init-env)         ; 包管理、PATH、代理、缓存与备份目录
(require 'init-proxy-control) ; Emacs 代理与 Clash 控制
(require 'init-editing)     ; 编辑行为、窗口与通用快捷键
(require 'init-completion)  ; Ivy 系列 + Company + YASnippet

;; 工作流
(require 'init-project)     ; 内置 project.el 与项目入口
(require 'init-project-compare) ; 中文文件与项目对比
(require 'init-dired)       ; Dired 预览与文件管理（需先于 init-ui：标签栏引用其变量）
(require 'init-shell)       ; Eshell / ansi-term / 异步命令
(require 'init-ssh-dashboard) ; SSH 主机工作台
(require 'init-ssh-host-preferences) ; 服务器名称、置顶和最近目录
(require 'init-ssh-workspace) ; 远程侧栏、Web 与后台传输
(require 'init-ssh-close-isolation) ; C-q 远程工作台缓冲区隔离
(require 'init-ssh-workspace-group) ; 远程工作台整体切换
(require 'init-ssh-connection-check) ; SSH 连接检测
(require 'init-server)      ; 终端打开文件时复用已运行的 Emacs

;; 外观
(require 'init-ui)          ; 字体、主题、模式行、标签栏
(require 'init-mo-status)   ; 系统状态栏与 Mole 采样
(require 'init-bear)        ; 无文件时的小熊
(require 'init-gui-shadow-guard) ; 图形界面切换时隐藏底层文本
(require 'init-bear-rhythm) ; 本机音乐节奏驱动小熊动画
(require 'init-launcher)    ; 中文统一启动器

;; 编程能力：LSP 通过 mode hook 生效，与语言模块的加载顺序无关。
(require 'init-lsp)         ; LSP 客户端编排：默认 lsp-bridge，可按需切 Eglot
(require 'init-flycheck)    ; 语法检查（LSP 缓冲区自动让位）
(require 'init-debug)       ; dap-mode 调试
(require 'init-git)         ; Magit
(require 'init-browse)      ; 浏览器
(require 'init-browser-sidebar) ; 浏览器书签侧边栏
(require 'init-codex)       ; Codex 代码咨询：C-c a c
(require 'init-deepseek)    ; DeepSeek 代码咨询：C-c d c

;; 语言模块
(require 'init-python)
(require 'init-rust)
(require 'init-cc)
(require 'init-go)
(require 'init-web)
(require 'init-markdown)
(require 'init-office)       ; Excel 与 Emacs 表格入口
(require 'init-key-audit)    ; 快捷键检查与单项恢复
(require 'init-command-zh)   ; 常用内置命令中文查询

;; 个人覆盖：lisp/local/init-local.el（不纳入版本管理），适合放密钥、机器专属路径。
(when (file-exists-p (expand-file-name "lisp/local/init-local.el" my/emacs-dir))
  (require 'init-local))

;; Custom 设置最后加载，确保它覆盖模块默认值。
(when (file-exists-p custom-file)
  (load custom-file 'noerror))

;; 自定义快捷键保护与空闲时冲突检查。
(require 'init-shortcut-priority)
(require 'init-shortcut-conflicts)
(my/protected-shortcuts-enable)
(my/shortcut-conflict-enable)

(provide 'init)

;;; init.el ends here
(put 'narrow-to-region 'disabled nil)
