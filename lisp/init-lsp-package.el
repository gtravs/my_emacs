;;; init-lsp-package.el --- 扩展插件配置 -*- lexical-binding: t -*-
;;; Commentary:
;; 这个文件包含所有插件的配置
;;; Code:

;; ========== 软件源配置 ==========
(require 'package)
;; 设置软件源镜像（加速下载）
(setq package-archives
      '(("gnu" . "https://elpa.gnu.org/packages/")
        ("melpa" . "https://melpa.org/packages/")
        ("nongnu" . "https://elpa.nongnu.org/nongnu/")
        ("org" . "https://orgmode.org/elpa/")))

;; 初始化包系统
(package-initialize)

;; 刷新包内容（仅在需要时）
;; 启动时不强制刷新软件源；需要安装或更新时再手动刷新。

;; ========== use-package 配置 ==========
;; 如果没有安装 use-package，则自动安装它
(unless (package-installed-p 'use-package)
  (message "正在安装 use-package...")
  (package-refresh-contents)
  (package-install 'use-package))

;; 配置 use-package
(require 'use-package)
(setq use-package-always-ensure t)
(setq use-package-verbose t)  ; 显示详细加载信息

;; ========== 核心设置 ==========
;; 完整的 Emacs 配置示例
(use-package exec-path-from-shell
  :ensure t
  :config
  (when (or (daemonp) (memq window-system '(mac ns x)))
    (setq exec-path-from-shell-variables
          '("PATH"
            "MANPATH"
            "CARGO_HOME"
            "RUSTUP_HOME"
            "JENV_ROOT"
            "SSH_AUTH_SOCK"
            "LANG"
            "LC_CTYPE"))
    
    (setq exec-path-from-shell-shell-name "fish")
    (exec-path-from-shell-initialize)))


;; 规范临时文件
(use-package no-littering
  :config
  (setq auto-save-file-name-transforms
        `((".*" ,(no-littering-expand-var-file-name "auto-save/") t))))

;; 备份和自动保存由 init-basic 统一管理。

;; Emacs 31 内置 Markdown Tree-sitter 与即时标记显示。
(when (and (>= emacs-major-version 31)
           (fboundp 'treesit-language-available-p)
           (treesit-language-available-p 'markdown)
           (treesit-language-available-p 'markdown-inline)
           (require 'markdown-ts-mode nil t))
  (add-to-list 'auto-mode-alist '("\\.md\\'" . markdown-ts-mode))
  (add-to-list 'auto-mode-alist '("\\.markdown\\'" . markdown-ts-mode))
  (add-hook 'markdown-ts-mode-hook
            (lambda ()
              (when (bound-and-true-p tree-sitter-mode) (tree-sitter-mode -1))
              (when (require 'markdown-ts-appear nil t)
                (markdown-ts-appear-mode 1)))))

;; md 
(use-package flymd
  :ensure t)

;; ========== Ivy 系列插件的美化增强 ==========

;; **1. 增强 Ivy 的视觉显示**
(use-package ivy
  :ensure t
  :config
  ;; 基础设置（你已配置的部分保持不变）
  (setq ivy-use-virtual-buffers t)
  (setq enable-recursive-minibuffers t)
  (setq ivy-re-builders-alist '((t . ivy--regex-ignore-order)))
  (setq ivy-initial-inputs-alist nil)

  ;; 🎨 新增：深度美化设置
  ;; 设置匹配结果的高亮面（face）
  (setq ivy-highlight-face 'font-lock-variable-name-face) ; 匹配部分高亮
  (setq ivy-current-match-face 'highlight) ; 当前选中项高亮
  ;; 最小高度和计数提示
  (setq ivy-height 15) ; 候选列表行数
  (setq ivy-count-format "(%d/%d) ") ; 显示计数，如 (5/10)
  ;; 使用箭头作为分隔符，更美观
  (setq ivy-format-function #'ivy-format-function-arrow)
  ;; 在命令顶部显示提示信息
  (setq ivy-display-style 'fancy)
  ;; 延迟后显示提示（避免输入时闪烁）
  (setq ivy-display-prompt-delay 0.2)
  (ivy-mode 1))

;; **2. 强化 Counsel 的样式集成**
(use-package counsel
  :after ivy
  :ensure t
  :config
  (global-set-key (kbd "M-x") 'counsel-M-x)
  ;; ... 你已有的其他按键绑定保持不变

  ;; 🎨 新增：为特定 Counsel 命令美化显示
  ;; 例如，让文件查找显示更丰富的文件信息
  (setq counsel-find-file-ignore-regexp "\\(?:^[#.]\\)\\|\\(?:[#~]$\\)\\|\\(?:^Icon?\\)")
  ;; 启用文件预览（在光标悬停时）
  (setq counsel-find-file-preview-side 'right)
  (setq counsel-find-file-size-truncate t)
  )

;; **3. 美化 Swiper 的搜索界面**
(use-package swiper
  :ensure t
  :bind (("C-s" . swiper)
         ("C-r" . swiper-backward))
  :config
  ;; 🎨 新增：增强 Swiper 的视觉反馈
  (setq swiper-action-recenter t) ; 匹配项居中显示
  (setq swiper-include-line-number-in-search t) ; 搜索时包含行号
  ;; 高亮所有匹配项（而不仅仅是当前行）
  (setq swiper-font-lock-exclude-number t)

  ;; 自定义 Swiper 的高亮颜色以匹配你的 ef-dark 主题[4](@ref)
  (custom-set-faces
   `(swiper-line-face ((t (:background "#2a2e3a" :foreground unspecified :distant-foreground unspecified)))) ; 当前行背景
   `(swiper-match-face-1 ((t (:background "#5d4d7a" :foreground "#ffffff" :weight bold)))) ; 匹配项1
   `(swiper-match-face-2 ((t (:background "#3a5d7a" :foreground "#ffffff" :weight bold)))) ; 匹配项2
   `(swiper-match-face-3 ((t (:background "#7a5d3a" :foreground "#ffffff" :weight bold)))) ; 匹配项3
   `(swiper-match-face-4 ((t (:background "#4d7a5d" :foreground "#ffffff" :weight bold)))) ; 匹配项4
   ))

;; **4. 增强 Ivy-Rich 的显示模式**
(use-package ivy-rich
  :ensure t
  :after (ivy all-the-icons)
  :init (ivy-rich-mode 1)
  :config
  ;; 🎨 新增：更丰富的列显示和转换器
  ;; 为 buffer 列表添加更多列（图标、项目、路径、大小、模式）
  (setq ivy-rich-display-transformers-list
        '(ivy-switch-buffer
          (:columns
           ((all-the-icons-ivy-rich-buffer-icon) ; 图标
            (ivy-rich-candidate (:width 0.3))    ; Buffer名称
            (ivy-rich-switch-buffer-project (:width 0.2 :face success)) ; 项目
            (ivy-rich-switch-buffer-path (:width 0.4 :face font-lock-comment-face)) ; 路径
            (ivy-rich-switch-buffer-size (:width 7 :face font-lock-constant-face)) ; 大小
            (ivy-rich-switch-buffer-mode (:width 0.12 :face font-lock-type-face)) ; 主模式
            (ivy-rich-switch-buffer-indicator (:width 0.1 :face error))) ; 指示器（如*修改*）
           :predicate
           (lambda (cand) (get-buffer cand)))
          ;; 也可以为其他命令（如counsel-M-x）定义丰富显示
          counsel-M-x
          (:columns
           ((all-the-icons-ivy-rich-function-icon) ; 命令图标
            (ivy-rich-candidate (:width 0.4))       ; 命令名
            (ivy-rich-counsel-function-docstring (:width 0.6 :face font-lock-doc-face))) ; 文档字符串
           :predicate
           (lambda (cand) (fboundp (intern cand))))))

  ;; 设置项目名称的获取方式（如果你使用 Projectile）
  (setq ivy-rich-project-root-cache-mode t)
  (setq ivy-rich-path-style 'abbrev) ; 路径显示风格：abbrev（缩写）或full（完整）
  )

;; **5. 强化 All-The-Icons-Ivy-Rich**
(use-package all-the-icons-ivy-rich
  :ensure t
  :after (ivy-rich all-the-icons)
  :init (all-the-icons-ivy-rich-mode 1)
  :config
  ;; 🎨 新增：确保图标正确加载并显示
  ;; 设置图标大小（可能需要根据你的字体调整）
  (setq all-the-icons-ivy-rich-icon-size 1.0)
  ;; 如果图标显示为乱码，确保已安装字体：
  ;; M-x all-the-icons-install-fonts
  )

;; **6. 可选：添加边际注释（Marginalia）进一步美化**
(use-package marginalia
  :ensure t
  :after ivy
  :init
  (marginalia-mode 1)
  :config
  ;; 在 minibuffer 中显示丰富的注解信息
  (setq marginalia-annotators
        '(marginalia-annotators-heavy marginalia-annotators-light nil))
  ;; 为特定命令启用注解
  (setq marginalia-command-filters
        '((counsel-find-file marginalia-annotate-file)
          (counsel-recentf marginalia-annotate-file)
          (counsel-projectile-find-file marginalia-annotate-file)))
  )

;; 使用普通 minibuffer，避免浮动候选窗口影响布局和焦点。
;; 将来实现悬浮统一入口时再单独设计显示方式。

;; ========== 最终通用配置建议 ==========
;; 确保在所有配置加载后，设置与你的 ef-dark 主题[4](@ref)协调的颜色
(add-hook 'after-init-hook
          (lambda ()
            ;; 如果当前是 ef-dark 主题，确保 ivy 颜色协调
            (when (eq (car custom-enabled-themes) 'ef-dark)
              (custom-set-faces
               `(ivy-current-match ((t (:background "#4a4f5c" :foreground "#ffffff" :weight bold)))) ; 当前匹配项
               `(ivy-minibuffer-match-face-1 ((t (:foreground "#8f9bb3")))) ; 匹配面1
               `(ivy-minibuffer-match-face-2 ((t (:foreground "#7b88a1")))) ; 匹配面2
               `(ivy-minibuffer-match-face-3 ((t (:foreground "#676f87")))) ; 匹配面3
               `(ivy-minibuffer-match-face-4 ((t (:foreground "#535a6d")))) ; 匹配面4
               ))))

(message "Ivy、Counsel、Swiper 美化配置加载完成！")

(use-package xref
  :ensure nil
  :config
  (setq xref-show-definitions-function #'xref-show-definitions-completing-read))

;; ========== 窗口管理 ==========
(use-package windmove
  :ensure t
  :bind
  (("C-<left>" . windmove-left)
   ("C-<right>" . windmove-right)
   ("M-<up>" . windmove-up)
   ("M-<down>" . windmove-down)))

;; ========== 项目管理 ==========
(use-package projectile
  :ensure t
  :config
  (projectile-mode +1)
  ;; 设置项目搜索路径
  (setq projectile-project-search-path '("~/Sec/Code/"))
  ;; 确保项目根目录识别函数链能识别各种项目标记
  (setq projectile-project-root-functions
        '(projectile-root-local
          projectile-root-marked
          projectile-root-bottom-up
          projectile-root-top-down
          projectile-root-top-down-recurring))
  ;; 添加 Cargo.toml 到识别标记列表中
  (add-to-list 'projectile-project-root-files-bottom-up "Cargo.toml")
  ;; 性能优化：使用 fd 替代 find
  (setq projectile-indexing-method 'alien)
  (when (executable-find "fd")
    (setq projectile-generic-command "fd . -0 --type f --color=never")))

;; 将 M-p 绑定到 projectile-find-file 命令
(define-key projectile-mode-map (kbd "M-p") 'projectile-find-file)

;; 文件缓冲区显示标签，Dired 和其他工具窗口不显示。
(defvar-local my/dired-preview-buffer nil
  "非空表示从 Dired 临时查看的文件，编辑后自动保留。")

(use-package centaur-tabs
  :demand t
  :init
  (setq centaur-tabs-set-icons nil
        centaur-tabs-set-modified-marker t
        centaur-tabs-cycle-scope 'tabs)
  :config
  (defun my/file-tab-hidden-p (buffer)
    "仅在文件缓冲区显示文件标签。"
    (not (buffer-file-name buffer)))
  (defun my/file-tab-buffers ()
    "只把访问文件的缓冲区加入标签列表。"
    (seq-filter (lambda (buffer)
                  (and (buffer-file-name buffer)
                       (not (buffer-local-value 'my/dired-preview-buffer buffer))))
                (buffer-list)))
  (defun my/file-tab-group ()
    "将已打开文件放在同一标签组。"
    '("文件"))
  (setq centaur-tabs-hide-tab-function #'my/file-tab-hidden-p
        centaur-tabs-buffer-list-function #'my/file-tab-buffers
        centaur-tabs-buffer-groups-function #'my/file-tab-group)
  (centaur-tabs-mode 1)
  :bind (("C-c t p" . centaur-tabs-backward)
         ("C-c t n" . centaur-tabs-forward)))

;; ========== 界面增强 ==========
;; 禁用 which-key 的自动模式，改为手动触发
(use-package which-key
  :config
  (which-key-mode -1)  ; 禁用自动模式
  ;; 设置手动调用的快捷键
  :bind
  (("C-c h k" . which-key-show-top-level)   ; 显示顶层快捷键
   ("C-c h p" . which-key-show-major-mode)  ; 显示当前主模式快捷键
   ("C-c h w" . which-key-show-full-hierarchy))) ; 显示完整层级

;; 现代化模式行
(use-package doom-modeline
  :init (setq doom-modeline-icon nil)
  :hook (after-init . doom-modeline-mode)
  :config
  (setq doom-modeline-height 25))

;; 精美主题
;;(use-package doom-themes
;;  :config
;;  (load-theme 'doom-peacock t))


(use-package ef-themes
  :ensure t ; 确保包已安装，若不存在则自动从 GNU ELPA 安装[1,6](@ref)
  :demand t ; 确保在Emacs启动时立即加载
  :init
  ;; 基本自定义设置（必须在加载主题前完成）[4](@ref)
  ;; 启用混合字体，使表格、代码块等使用等宽字体，保证对齐
  (setq modus-themes-mixed-fonts t)
  ;; 让UI元素（如模式栏）使用比例字体（如果喜欢的话）
  ;; (setq ef-themes-variable-pitch-ui t) ; 取消注释以启用

  ;; 自定义标题样式：1级标题使用细体可变宽字体并放大，2级标题加粗并稍放大，其余级别使用等宽字体[4](@ref)
  (setq modus-themes-headings
        '((1 . (variable-pitch light 1.9))
          (2 . (variable-pitch bold 1.6))
          (t . (monospace 1.2))))

  ;; 可以设置在两个主题间快速切换，例如在 ef-dark 和 ef-light 之间切换[4](@ref)
  ;; (setq ef-themes-to-toggle '(ef-dark ef-light))

  :config
  ;; 在加载主题前，禁用所有其他已启用的主题，防止样式冲突[4](@ref)
  (mapc #'disable-theme custom-enabled-themes)

  ;; 加载 ef-dark 主题[4](@ref)
  (load-theme 'ef-bio :no-confirm) ; 使用 :no-confirm 避免确认提示

  ;; 或者，使用 ef-themes 提供的命令加载，它会自动运行一些后期处理钩子[4](@ref)
  ;; (ef-themes-select 'ef-dark)
)


;; 图标支持
(use-package all-the-icons
  :if (display-graphic-p))

;; ========== Git 集成 ==========
;; Git 管理（Magit 是必装神器）
(use-package magit
  :bind ("C-x g" . magit-status))

;; ========== 编辑增强 ==========
;; 快速跳转
(use-package avy
  :bind
  (("C-." . avy-goto-char-timer)
   ("C-," . avy-goto-line)))

;; 工作入口和交互式终端。

(defun my/terminal ()
  "打开或返回内置的交互式终端；已有进程继续运行。"
  (interactive)
  (let ((buffer (get-buffer "*Home Terminal*")))
    (if (and (buffer-live-p buffer) (get-buffer-process buffer)
             (process-live-p (get-buffer-process buffer)))
        (switch-to-buffer buffer)
      (let ((shell (or (getenv "SHELL") shell-file-name "/bin/sh"))
            (default-directory (if (or (file-remote-p default-directory)
                                       (not (file-directory-p default-directory)))
                                   (expand-file-name "~/")
                                 default-directory)))
        (unless (file-executable-p shell)
          (user-error "找不到可执行的 Shell：%s" shell))
        (when (buffer-live-p buffer)
          (with-current-buffer buffer
            (rename-buffer "*Home Terminal (finished)*" t)))
        (ansi-term shell "Home Terminal")))))

(defun my/recent-files ()
  "选择最近打开的文件。"
  (interactive)
  (require 'recentf)
  (unless recentf-mode (recentf-mode 1))
  (if recentf-list
      (call-interactively #'counsel-recentf)
    (message "暂无最近文件")))

(defun my/workflow ()
  "通过统一入口打开文件、项目、命令或交互式终端。"
  (interactive)
  (let* ((actions '(("文件" . find-file)
                    ("目录" . my/dired-open-directory)
                    ("项目" . projectile-switch-project)
                    ("最近文件" . my/recent-files)
                    ("缓冲区" . ivy-switch-buffer)
                    ("命令" . counsel-M-x)
                    ("终端" . my/terminal)))
         (choice (completing-read "工作入口: " actions nil t)))
    (call-interactively (cdr (assoc choice actions)))))

(global-set-key (kbd "C-c h t") #'my/terminal)
(global-set-key (kbd "C-c h r") #'my/recent-files)
(global-set-key (kbd "C-c SPC") #'my/workflow)

;; 选择代码后向本机 Codex 咨询；异步运行，不修改当前文件。
(require 'subr-x)
(require 'json)
(defvar-local my/codex-chat-process nil)
(defvar-local my/codex-chat-input-start nil)
(defvar-local my/codex-chat-busy t)

(defvar my/codex-chat-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map text-mode-map)
    (define-key map (kbd "C-c C-c") #'my/codex-chat-send)
    map))

(define-derived-mode my/codex-chat-mode text-mode "Codex对话"
  "Codex 连续咨询；输入问题后按 C-c C-c 发送。")

(defun my/codex-chat-write (process text)
  (let ((buffer (process-buffer process)))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (let ((inhibit-read-only t) (moving (= (point) (point-max))))
          (goto-char (point-max))
          (insert text)
          (when moving (goto-char (point-max))))))))

(defun my/codex-chat-request (process request)
  (process-send-string process (concat (json-encode request) "\n")))

(defun my/codex-chat-submit (process question)
  (my/codex-chat-request process
    `((id . 3) (method . "turn/start")
      (params . ((threadId . ,(process-get process 'thread-id))
                 (input . [((type . "text") (text . ,question))]))))))

(defun my/codex-chat-send ()
  "发送当前对话窗口底部输入的问题。"
  (interactive)
  (unless (and (process-live-p my/codex-chat-process) my/codex-chat-input-start)
    (user-error "Codex 会话已关闭"))
  (when my/codex-chat-busy (user-error "请等待当前回答完成"))
  (let ((question (string-trim (buffer-substring-no-properties my/codex-chat-input-start (point-max)))))
    (when (string-empty-p question) (user-error "请输入问题"))
    (setq my/codex-chat-busy t)
    (goto-char (point-max))
    (insert "\n\nCodex：\n")
    (my/codex-chat-submit my/codex-chat-process question)))

(defun my/codex-chat-filter (process chunk)
  "处理 Codex app-server 的逐行 JSON 事件。"
  (let* ((pending (concat (or (process-get process 'pending) "") chunk))
         (lines (split-string pending "\n"))
         (tail (car (last lines))))
    (process-put process 'pending tail)
    (dolist (line (butlast lines))
      (unless (string-empty-p line)
        (condition-case err
            (let* ((event (json-parse-string line :object-type 'alist :array-type 'list :null-object nil :false-object nil))
                   (id (alist-get 'id event))
                   (method (alist-get 'method event))
                   (params (alist-get 'params event))
                   (failure (alist-get 'error event)))
              (cond
               (failure
                (my/codex-chat-write process (format "\nCodex 错误：%s\n" (alist-get 'message failure)))
                (delete-process process))
               ((eql id 1)
                (my/codex-chat-request process
                  `((id . 2) (method . "thread/start")
                    (params . ((cwd . ,(process-get process 'cwd)) (sandbox . "read-only")
                               (approvalPolicy . "never") (ephemeral . t))))))
               ((eql id 2)
                (process-put process 'thread-id (alist-get 'id (alist-get 'thread (alist-get 'result event))))
                (my/codex-chat-submit process (process-get process 'initial-prompt)))
               ((equal method "item/agentMessage/delta")
                (my/codex-chat-write process (or (alist-get 'delta params) "")))
               ((equal method "turn/completed")
                (let* ((turn (alist-get 'turn params)) (status (alist-get 'status turn)))
                  (unless (equal status "completed")
                    (my/codex-chat-write process (format "\n[状态：%s %s]" status (or (alist-get 'error turn) "")))))
                (my/codex-chat-write process "\n\n你（输入后按 C-c C-c）：\n")
                (when (buffer-live-p (process-buffer process))
                  (with-current-buffer (process-buffer process)
                    (setq my/codex-chat-busy nil
                          my/codex-chat-input-start (copy-marker (point-max))))))))
          (error (my/codex-chat-write process (format "\n[流式消息解析失败：%s]\n" (error-message-string err)))))))))

(defun my/codex-ask-region (begin end question)
  "把选区和问题发送给 Codex，实时显示并支持后续追问。"
  (interactive
   (progn
     (unless (use-region-p) (user-error "请先选中要咨询的代码"))
     (list (region-beginning) (region-end) (read-string "咨询 Codex: "))))
  (when (string-empty-p (string-trim question)) (user-error "请输入问题"))
  (let* ((codex (or (executable-find "codex")
                    (let ((fallback "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"))
                      (when (file-executable-p fallback) fallback))))
         (source (or (and buffer-file-name (file-name-nondirectory buffer-file-name)) (buffer-name)))
         (content (buffer-substring-no-properties begin end))
         (cwd (if (file-remote-p default-directory) (expand-file-name "~/") default-directory))
         (prompt (format "请针对以下用户选中的代码回答问题。只提供建议和解释，不要修改文件。\n文件名：%s\n问题：%s\n\n选中内容：\n%s" source question content)))
    (unless codex (user-error "未找到 codex；请确保已安装并加入 PATH"))
    (let ((output (generate-new-buffer "*Codex 咨询*"))
          (log-buffer (generate-new-buffer " *Codex 服务日志*")))
      (with-current-buffer output
        (my/codex-chat-mode)
        (insert (format "咨询：%s\n文件：%s\n\nCodex：\n" question source))
        (let ((process (make-process
                        :name "codex-chat" :buffer output :stderr log-buffer
                        :command (list codex "app-server") :coding 'utf-8-unix
                        :connection-type 'pipe :noquery t :filter #'my/codex-chat-filter
                        :sentinel (lambda (proc event)
                                    (when (memq (process-status proc) '(exit signal))
                                      (my/codex-chat-write proc (format "\n[Codex 会话结束：%s]\n" (string-trim event)))
                                      (when (buffer-live-p (process-get proc 'log-buffer))
                                        (when (buffer-live-p (process-buffer proc))
                                          (with-current-buffer (process-buffer proc)
                                            (goto-char (point-max))
                                            (insert (with-current-buffer (process-get proc 'log-buffer) (buffer-string)))))
                                        (kill-buffer (process-get proc 'log-buffer))))))))
          (setq my/codex-chat-process process)
          (process-put process 'log-buffer log-buffer)
          (process-put process 'cwd cwd)
          (process-put process 'initial-prompt prompt)
          (my/codex-chat-request process '((id . 1) (method . "initialize")
                                           (params . ((clientInfo . ((name . "emacs") (version . "1.0")))))))
          (add-hook 'kill-buffer-hook (lambda () (when (process-live-p my/codex-chat-process) (delete-process my/codex-chat-process))) nil t)))
      (pop-to-buffer output))))
(global-set-key (kbd "C-c a c") #'my/codex-ask-region)

;; ========== 语法检查 ==========
(use-package flycheck
  :hook (after-init . global-flycheck-mode)
  :config
  ;; 配置 flycheck 使用 LSP 诊断
  (setq flycheck-check-syntax-automatically '(save mode-enabled)))

(use-package flycheck-rust
  :ensure t
  :hook (rust-mode . flycheck-rust-setup))

;; ========== LSP 配置 ==========
;; lsp-mode - 语言服务器协议支持
(use-package lsp-mode
  :ensure t
  :commands (lsp lsp-deferred)
  :hook (((c-mode c++-mode python-mode rust-mode js-mode typescript-mode java-mode go-mode)
          . lsp-deferred))
  
  :config
  (setq lsp-rust-analyzer-server-command '("rust-analyzer"))
  ;; 基本配置
  (setq lsp-keymap-prefix "C-c l")
  (setq lsp-headerline-breadcrumb-enable nil)
  
  ;; 性能优化
  (setq lsp-enable-symbol-highlighting nil)
  (setq lsp-enable-on-type-formatting nil)
  (setq lsp-enable-code-action-on-save nil)  ; 保存时不隐式改动代码
  (setq lsp-enable-snippet t)  ; 启用代码片段支持

  
  ;; 诊断显示 - 使用 flycheck 而不是 lsp-ui
  (setq lsp-diagnostics-provider :flycheck)  ; 通过 Flycheck 显示 LSP 诊断
  (setq lsp-enable-file-watchers nil)
  
  ;; UI 配置
  (setq lsp-signature-auto-activate t)
  (setq lsp-modeline-diagnostics-scope :workspace)
  (setq lsp-modeline-code-actions-enable t)
  
  ;; 格式化设置
  (setq lsp-format-on-save nil)  ; 默认不格式化，由各语言配置决定
  
  ;; 启用 LSP 支持的补全
  (setq lsp-completion-provider :capf)  ; 使用 Emacs 的 completion-at-point-functions
  (setq lsp-enable-completion t)
  (setq lsp-enable-indentation t)
  
  ;; 修复 LSP 与 company-mode 的集成
  (setq lsp-completion-enable-additional-text-edit t)
  (setq lsp-completion-enable-snippet t))

;; lsp-ui - lsp-mode 的 UI 扩展
(use-package lsp-ui
  :ensure t
  :commands lsp-ui-mode
  :hook (lsp-mode . lsp-ui-mode)
  :config
  (setq lsp-ui-peek-enable t)
  (setq lsp-ui-sideline-enable nil)  ; 默认禁用 sideline
  (setq lsp-ui-doc-enable t)  ; 启用文档显示
  (setq lsp-ui-doc-show-with-cursor t)
  (setq lsp-ui-doc-show-with-mouse t)
  (setq lsp-ui-doc-delay 0.5)
  
  ;; 侧边栏符号导航
  (setq lsp-ui-sideline-ignore-duplicate t)
  (setq lsp-ui-sideline-show-hover nil))

;; 公司模式（自动补全）
(use-package company
  :hook (after-init . global-company-mode)
  :bind ("C-c TAB" . company-complete)
  :config
  (setq company-minimum-prefix-length 2)
  (setq company-idle-delay 0.25)
  (setq company-tooltip-limit 10)
  (setq company-selection-wrap-around t)
  
  ;; 配置公司模式后端
  (setq company-backends
        '((company-capf :with company-yasnippet)  ; completion-at-point-functions
          company-files
          company-keywords
          company-clang
          company-dabbrev))
  
  ;; 为 LSP 设置特别的补全设置
  (add-hook 'lsp-mode-hook
            (lambda ()
              (set (make-local-variable 'company-backends)
                   '((company-capf :with company-yasnippet)
                     company-files)))))

;; 代码片段支持
(use-package yasnippet
  :ensure t
  :config
  (yas-global-mode 1))

;; ========== 语言特定配置 ==========

;; Python 配置
(use-package python
  :ensure nil
  :hook (python-mode . (lambda ()
                         (setq indent-tabs-mode nil
                               tab-width 4
                               python-indent-offset 4)
                         (subword-mode 1)))
  :config
  (when (executable-find "python3")
    (setq python-shell-interpreter "python3")))

(use-package lsp-pyright
  :ensure t
  :custom (lsp-pyright-langserver-command "pyright") ;; or basedpyright
  :hook (python-mode . (lambda () (require 'lsp-pyright))))

;; 虚拟环境管理
(use-package pyvenv
  :ensure t
  :hook (python-mode . pyvenv-mode)
  :config
  (setq pyvenv-mode-line-indicator '(pyvenv-virtual-env-name (" [venv:" pyvenv-virtual-env-name "] ")))
  :bind ("C-c p v" . pyvenv-workon))

;; 代码格式化
(use-package blacken
  :ensure t
  :after python
  :hook (python-mode . (lambda ()
                          (when (executable-find (if (boundp 'blacken-executable) blacken-executable "black"))
                            (blacken-mode 1))))
  :config
  (setq blacken-line-length 88))

;; Rust 配置
(use-package rust-mode
  :ensure t
  :mode "\\.rs\\'"
  :hook (rust-mode . (lambda ()
                       (setq indent-tabs-mode nil
                             tab-width 4)
                       (subword-mode +1)))
  :config
  (setq rust-format-on-save t)
  ;;; (setq rust-analyzer-server-command '("rust-analyzer"))
  )

;; Cargo 集成
(use-package cargo
  :ensure t
  :hook (rust-mode . cargo-minor-mode))


;; C/C++ 配置
(use-package cc-mode
  :ensure nil
  :hook ((c-mode c++-mode) . (lambda ()
                              (setq indent-tabs-mode nil
                                    tab-width 4
                                    c-basic-offset 4))))




;; Go 配置
(use-package go-mode
  :ensure t
  :mode "\\.go\\'"
  :hook (go-mode . (lambda ()
                    (setq tab-width 4
                          indent-tabs-mode t))))  ; Go 语言使用 Tab 进行缩进


;; JavaScript/TypeScript 配置
(use-package typescript-mode
  :ensure t
  :mode "\\.ts\\'"
  :hook (typescript-mode . (lambda ()
                            (setq indent-tabs-mode nil
                                  tab-width 2
                                  typescript-indent-level 2)
                            (subword-mode +1))))


;; JSX/TSX 支持
(use-package tree-sitter
  :ensure t
  :config
  (global-tree-sitter-mode)
  (add-hook 'tree-sitter-after-on-hook #'tree-sitter-hl-mode))

(use-package tree-sitter-langs
  :ensure t
  :after tree-sitter)

;; React 专用模式
(use-package rjsx-mode
  :ensure t
  :mode ("\\.jsx\\'" "\\.tsx\\'")
  :hook (rjsx-mode . (lambda ()
                      (setq js-indent-level 2
                            js-switch-indent-offset 2))))

;; Vue.js 配置
(use-package vue-mode
  :ensure t
  :mode ("\\.vue\\'")
  :hook (vue-mode . (lambda ()
                     (setq indent-tabs-mode nil
                           tab-width 2
                           vue-html-indent 2
                           vue-attr-indent 2
                           vue-script-indent 2
                           vue-style-indent 2)
                     (subword-mode +1)))
  :config
  (setq vue-modes '((vue-html-mode html-mode)
                    (vue-style-mode css-mode)
                    (vue-script-mode js-mode))))

;; Web 开发通用工具
(use-package add-node-modules-path
  :ensure t
  :hook ((js-mode typescript-mode rjsx-mode vue-mode) . add-node-modules-path))

(use-package prettier-js
  :ensure t
  :hook ((js-mode typescript-mode js2-mode rjsx-mode vue-mode) . prettier-js-mode)
  :config
  (setq prettier-js-args '("--trailing-comma" "all"
                           "--single-quote" "true"
                           "--print-width" "80")))

;; ========== 快捷键增强 ==========
(global-set-key (kbd "C-c l r") #'lsp-rename)
(global-set-key (kbd "C-c l a") #'lsp-execute-code-action)
(global-set-key (kbd "C-c l d") #'lsp-describe-thing-at-point)
(global-set-key (kbd "C-c l h") #'lsp-ui-doc-glance)
(global-set-key (kbd "C-c l s") #'lsp-signature-help)

;; 各语言格式化单独配置，避免多个格式化器在保存时冲突。




;; error

;; 1. 定义缺失的变量，解决 lsp-disabled-clients 未定义的问题
(defvar lsp-disabled-clients nil "List of disabled LSP clients.")

;; 2. 完全禁用 LSP 警告（包括 emacs-lisp-mode 中的警告）
(setq lsp-warn-no-matched-clients nil)  ; 禁用"没有匹配的LSP客户端"警告
(setq lsp-log-io nil)                   ; 不记录LSP IO
(setq lsp-print-io nil)                 ; 不打印LSP IO
;; 使用 Emacs 默认警告级别，便于发现配置问题。
;; (setq warning-minimum-level :error)     ; 只显示错误级别以上的警告

;; ef-themes 2 使用 modus-themes 的共享设置，上方已在加载主题前配置。

;; 4. 禁止显示警告缓冲区
;; (setq warning-minimum-log-level :error) ; 日志中只记录错误
;; (setq display-warning-minimum-level :error) ; 只显示错误以上的警告
;; (setq byte-compile-warnings nil)        ; 禁止字节编译警告


;; Dired 和目录导航
(defun my/dired-directory (directory)
  "在右侧显示 DIRECTORY，空间不足时复用当前窗口。"
  (let* ((buffer (dired-noselect directory))
         (window (or (get-buffer-window buffer (selected-frame))
                     (display-buffer-in-side-window
                      buffer '((side . right) (slot . 0) (window-width . 0.4))))))
    (if (window-live-p window)
        (select-window window)
      (switch-to-buffer buffer))))

(defun my/dired-open-directory (directory)
  "选择任意 DIRECTORY 并在右侧打开。"
  (interactive (list (read-directory-name "打开目录: " default-directory nil t)))
  (my/dired-directory directory))

(defun my/dired-project-root ()
  "在右侧打开当前 Projectile 项目根目录。"
  (interactive)
  (let ((root (projectile-project-root)))
    (unless root (user-error "当前目录不属于 Projectile 项目"))
    (my/dired-directory root)))

(defun my/dired-promote-preview (&rest _)
  "编辑预览时将它保留为普通文件标签。"
  (when my/dired-preview-buffer
    (setq my/dired-preview-buffer nil)
    (remove-hook 'after-change-functions #'my/dired-promote-preview t)
    (when (fboundp 'centaur-tabs-buffer-update-groups)
      (centaur-tabs-buffer-update-groups))))

(defun my/dired-fit-window (window)
  "根据目录内容调整标记的下方 Dired WINDOW 的高度。"
  (when (and (window-live-p window)
             (window-parameter window 'my-dired-auto-fit)
             (with-current-buffer (window-buffer window) (derived-mode-p 'dired-mode)))
    (let* ((frame-height (frame-height (window-frame window)))
           (maximum (max 6 (floor (* frame-height 0.4)))))
      (condition-case nil
          (let ((fit-window-to-buffer-horizontally nil))
            (fit-window-to-buffer window maximum 6))
        (error nil)))))

(defun my/dired-fit-after-read ()
  "刷新目录后调整使用自动高度的窗口。"
  (dolist (window (get-buffer-window-list (current-buffer) nil t))
    (my/dired-fit-window window)))
(add-hook 'dired-after-readin-hook #'my/dired-fit-after-read)

(defun my/dired-open-file (preview)
  "在代码窗口打开文件；PREVIEW 非空时只临时查看新文件。"
  (let ((file (dired-get-file-for-visit))
        (origin (selected-window)))
    (if (file-directory-p file)
        (progn (dired-find-file) (my/dired-fit-window (selected-window)))
      (let* ((target (or (cl-find-if
                          (lambda (window)
                            (and (not (eq window origin))
                                 (not (window-dedicated-p window))
                                 (not (with-current-buffer (window-buffer window)
                                        (derived-mode-p 'dired-mode)))))
                          (window-list))
                         (condition-case nil
                             (let* ((height (window-total-height origin))
                                    (lower (split-window-below (- (max 1 (floor (* height 0.4)))))))
                               (set-window-buffer lower (window-buffer origin))
                               (set-window-parameter lower 'my-dired-auto-fit t)
                               (my/dired-fit-window lower)
                               (select-window lower)
                               origin)
                           (error nil))))
             (existing (get-file-buffer file)))
        (unless target (user-error "没有可用的代码窗口；请扩大窗口后重试"))
        (let ((buffer (find-file-noselect file)))
          (with-current-buffer buffer
            (cond
             ((not preview)
              (setq my/dired-preview-buffer nil)
              (remove-hook 'after-change-functions #'my/dired-promote-preview t))
             ((not existing)
              (setq my/dired-preview-buffer t)
              (add-hook 'after-change-functions #'my/dired-promote-preview nil t))))
          (set-window-buffer target buffer)
          (when (fboundp 'centaur-tabs-buffer-update-groups)
            (with-selected-window target (centaur-tabs-buffer-update-groups))))))))

(defun my/dired-preview-file ()
  "在代码窗口临时预览文件，保留目录窗口。"
  (interactive)
  (my/dired-open-file t))

(defun dired-open-in-best-window ()
  "在代码窗口打开文件并将其保留为标签。"
  (interactive)
  (my/dired-open-file nil))

(define-key dired-mode-map (kbd "RET") #'my/dired-preview-file)
(define-key dired-mode-map (kbd "<return>") #'my/dired-preview-file)
(define-key dired-mode-map (kbd "C-o") #'dired-open-in-best-window)
(define-key dired-mode-map (kbd "C-c o") #'dired-open-in-best-window)
;; F 新建空文件；+ 继续用于新建目录。
(define-key dired-mode-map (kbd "F") #'dired-create-empty-file)

(defun switch-to-dired-buffer ()
  "打开当前目录的 Dired。"
  (interactive)
  (dired default-directory))

(defun my/split-window-dired (side)
  "在当前窗口的 SIDE 分屏显示当前目录，焦点留在原窗口。"
  (let* ((directory default-directory)
         (size (if (eq side 'below) (window-total-height) (window-total-width)))
         (amount (max 1 (floor (* size 0.4))))
         (window (condition-case nil
                     (if (eq side 'below)
                         (split-window-below (- amount))
                       (split-window-right (- amount)))
                   (error nil))))
    (unless window (user-error "当前窗口太小，无法分屏显示目录"))
    (set-window-buffer window (dired-noselect directory))
    (when (eq side 'below)
      (set-window-parameter window 'my-dired-auto-fit t)
      (my/dired-fit-window window))))

(defun split-window-below-and-switch-to-dired ()
  "在下方分屏显示当前目录。"
  (interactive)
  (my/split-window-dired 'below))

(defun split-window-right-and-switch-to-dired ()
  "在右侧分屏显示当前目录。"
  (interactive)
  (my/split-window-dired 'right))

(global-set-key (kbd "C-c 2") #'split-window-below-and-switch-to-dired)
(global-set-key (kbd "C-c 3") #'split-window-right-and-switch-to-dired)
;; 选择目录进入 Dired；选择文件打开文件内容。
(global-set-key (kbd "C-x C-d") #'find-file)
(global-set-key (kbd "C-c d d") #'my/dired-open-directory)
(global-set-key (kbd "C-c d p") #'my/dired-project-root)
(global-set-key (kbd "C-c d b") #'bookmark-jump)

;; eshell split
(defun my/eshell-always-right ()
  "总是在右侧新窗口打开 eshell。"
  (interactive)
  (split-window-right)  ; 垂直分割
  (other-window 1)      ; 移到右侧窗口
  (eshell))             ; 打开 eshell

(global-set-key (kbd "C-c e") 'my/eshell-always-right)  ; 绑定到 C-c e

(use-package dap-mode
  :after lsp-mode
  :config
  ;; 加载针对不同语言的调试工具
  (require 'dap-cpptools)   ; 如果你用这个
  ;; 或者
  (require 'dap-gdb-lldb)  ; 通常用于 Rust/C/C++
  (dap-mode 1)
  (dap-ui-mode 1))


;;; init-package.el ends here
(provide 'init-lsp-package)
