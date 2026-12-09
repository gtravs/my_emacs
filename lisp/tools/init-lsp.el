;;; init-lsp.el --- LSP 客户端编排：默认 lsp-bridge，按需 Eglot -*- lexical-binding: t -*-

;;; Commentary:

;; 设计原则
;;   1. 同一个缓冲区同一时刻只运行一个 LSP 客户端，避免补全和诊断互相干扰。
;;   2. 默认 lsp-bridge：请求在外部 Python 进程里异步处理，补全快、不卡 Emacs。
;;   3. Eglot 是内置备用方案：个别项目想用官方客户端时，按 C-c l e 即时切换。
;;   4. lsp-mode 不再启用；旧配置保留在 git 历史中，随时可以回退。
;;
;; 快捷键（C-c l 前缀，两个客户端共用，自动分发）
;;   C-c l g  跳转定义            C-c l f  查找引用
;;   C-c l i  查找实现            C-c l r  重命名
;;   C-c l a  代码动作            C-c l d  查看文档
;;   C-c l n  下一个诊断          C-c l p  上一个诊断
;;   C-c l m  当前文件符号        C-c l F  格式化
;;   C-c l t  当前缓冲区切换客户端
;;   C-c l e  当前缓冲区改用 Eglot
;;   C-c l b  当前缓冲区改回 lsp-bridge
;;   C-c l D  切换全局默认客户端
;;   C-c l R  重启 lsp-bridge 进程
;;   C-c l ?  状态与自检

;;; Code:

(require 'xref)
(require 'flymake)
(require 'imenu)
(require 'eldoc)

;; lsp-bridge 是源码加载的第三方库，字节编译本文件时需要这些声明来消除警告。
(declare-function lsp-bridge-mode "lsp-bridge" (&optional arg))
(declare-function lsp-bridge-find-def "lsp-bridge" ())
(declare-function lsp-bridge-find-references "lsp-bridge" ())
(declare-function lsp-bridge-find-impl "lsp-bridge" ())
(declare-function lsp-bridge-rename "lsp-bridge" ())
(declare-function lsp-bridge-code-action "lsp-bridge" ())
(declare-function lsp-bridge-popup-documentation "lsp-bridge" ())
(declare-function lsp-bridge-diagnostic-jump-next "lsp-bridge" ())
(declare-function lsp-bridge-diagnostic-jump-prev "lsp-bridge" ())
(declare-function lsp-bridge-imenu "lsp-bridge-imenu" ())
(defvar lsp-bridge-imenu-function)
(declare-function lsp-bridge-auto-format-code "lsp-bridge" ())
(declare-function lsp-bridge-kill-process "lsp-bridge" ())
(declare-function lsp-bridge-restart-process "lsp-bridge" ())
(declare-function lsp-bridge-process-live-p "lsp-bridge" ())
(declare-function eglot-ensure "eglot" ())
(declare-function eglot-current-server "eglot" ())
(declare-function eglot-shutdown "eglot" (server &optional interactive timeout preserve-buffers))
(declare-function eglot-shutdown-all "eglot" (&optional preserve-buffers))
(declare-function eglot-rename "eglot" (newname))
(declare-function eglot-code-actions "eglot" ())
(declare-function eglot-format "eglot" ())
(declare-function eglot-find-implementation "eglot" ())
(declare-function eglot--server-name "eglot" (server))
(declare-function global-lsp-bridge-mode "lsp-bridge" ())
(declare-function flycheck-mode "flycheck" (&optional arg))
(declare-function company-mode "company" (&optional arg))

(defvar lsp-bridge-mode)
(defvar lsp-bridge-python-command)
(defvar lsp-bridge-log-level)
(defvar lsp-bridge-auto-format-code-idle)
(defvar lsp-bridge-disable-backup)
(defvar lsp-bridge-enable-predicates)
(defvar lsp-bridge-enable-hover-diagnostic)
(defvar lsp-bridge-enable-signature-help)
(defvar lsp-bridge-enable-inlay-hint)
(defvar lsp-bridge-python-lsp-server)
(defvar lsp-bridge-python-multi-lsp-server)
(defvar lsp-bridge-default-mode-hooks)
(defvar lsp-bridge-mark-ring)
(defvar acm-backend-capf-mode-hooks)
(defvar eglot--managed-mode)
(defvar eglot-watch-files-outside-project-root)
(defvar eglot-max-file-watches)
(defvar eglot-server-programs)
(defvar flycheck-mode)
(defvar company-mode)

;; ===========================================================================
;; 可配置项
;; ===========================================================================
(defgroup my-lsp nil
  "LSP 客户端编排。"
  :group 'tools)

(defcustom my/lsp-default-client 'lsp-bridge
  "新缓冲区默认使用的 LSP 客户端。"
  :type '(choice (const :tag "lsp-bridge（默认，异步补全）" lsp-bridge)
                 (const :tag "Eglot（内置，轻量）" eglot))
  :group 'my-lsp)

(defcustom my/lsp-bridge-directory
  (expand-file-name "site-lisp/lsp-bridge" user-emacs-directory)
  "lsp-bridge 源码目录。"
  :type 'directory
  :group 'my-lsp)

(defcustom my/lsp-bridge-python
  (expand-file-name "var/lsp-bridge-venv/bin/python3" user-emacs-directory)
  "运行 lsp_bridge.py 的 Python 解释器（推荐使用独立虚拟环境）。"
  :type 'file
  :group 'my-lsp)

;; ===========================================================================
;; 缓冲区级的客户端选择
;; ===========================================================================
(defvar-local my/lsp-client-override nil
  "当前缓冲区显式选择的 LSP 客户端；nil 表示跟随全局默认。")

(defun my/lsp-client-here ()
  "返回当前缓冲区实际生效的 LSP 客户端。"
  (cond
   ((bound-and-true-p eglot--managed-mode) 'eglot)
   ((bound-and-true-p lsp-bridge-mode) 'lsp-bridge)
   (my/lsp-client-override)
   (t my/lsp-default-client)))

(defun my/lsp--bridge-allowed-p ()
  "`global-lsp-bridge-mode' 的启用谓词：Eglot 缓冲区不启用 lsp-bridge。"
  (not (eq (or my/lsp-client-override my/lsp-default-client) 'eglot)))

(defun my/lsp--buffer-size-ok-p ()
  "超大文件不启用 lsp-bridge，避免语言服务器把 Emacs 拖慢。"
  (< (buffer-size) 800000))

(defun my/lsp-project-root (filepath)
  "从 FILEPATH 向上查找项目根目录。
lsp-bridge 默认用 `dir-locals-find-file'，它只认 .dir-locals.el，不认 .git，
会让跨文件跳转/补全退化成单文件模式；这里按版本控制标记和 project.el 补齐。"
  ;; locate-dominating-file 可能返回 ~/...，外部进程的 cwd 不会展开波浪号。
  (expand-file-name
   (or (locate-dominating-file filepath ".git")
       (locate-dominating-file filepath ".hg")
       (locate-dominating-file filepath ".svn")
       (locate-dominating-file filepath ".dir-locals.el")
       (when-let* ((project (project-current nil (file-name-directory filepath))))
         (project-root project))
       (file-name-directory filepath))))

(defun my/lsp--bridge-mode-hook ()
  "lsp-bridge 启用后，关闭重复的补全与语法检查来源。"
  (when lsp-bridge-mode
    (when (bound-and-true-p company-mode)  (company-mode -1))
    (when (bound-and-true-p flycheck-mode) (flycheck-mode -1))))

(defun my/lsp--turn-off-flycheck ()
  "LSP 缓冲区里关闭 Flycheck。
`global-flycheck-mode' 会在主模式切换后重新开启 Flycheck，所以这个函数
需要挂在 `after-change-major-mode-hook' 的末尾才能压住它。"
  (when (and (or (bound-and-true-p lsp-bridge-mode)
                 (bound-and-true-p eglot--managed-mode))
             (bound-and-true-p flycheck-mode))
    (flycheck-mode -1)))

;; ===========================================================================
;; lsp-bridge
;; ===========================================================================
(if (not (file-directory-p my/lsp-bridge-directory))
    (display-warning
     'my-lsp
     (format "未找到 lsp-bridge：%s。运行 M-x my/lsp-show-install-guide 查看安装步骤。"
             my/lsp-bridge-directory)
     :warning)

  (add-to-list 'load-path my/lsp-bridge-directory)
  (require 'lsp-bridge)

  ;; Python 解释器与运行参数
  (when (file-executable-p my/lsp-bridge-python)
    (setq lsp-bridge-python-command my/lsp-bridge-python))

  ;; 让语言服务器拿到真实项目根（否则跨文件定义/补全会失败）。
  (setq lsp-bridge-get-project-path-by-filepath #'my/lsp-project-root)
  (setq lsp-bridge-log-level 'default
        ;; 不在空闲时自动格式化，避免“存疑的隐式改动”
        lsp-bridge-auto-format-code-idle nil
        ;; 保留本配置统一的备份策略
        lsp-bridge-disable-backup nil
        lsp-bridge-enable-hover-diagnostic nil ; 悬停诊断会在光标移动时增加开销
        lsp-bridge-enable-signature-help t
        lsp-bridge-enable-inlay-hint nil)

  ;; lsp-bridge 默认用 basedpyright；本机装的是 pyright 时自动切换，
  ;; 避免“找不到 basedpyright-langserver”导致整个 LSP 功能被关闭。
  (setq lsp-bridge-python-lsp-server
        (if (executable-find "basedpyright-langserver") "basedpyright" "pyright"))
  ;; 多服务器组合需要 ruff；缺依赖时退回单服务器模式。
  (setq lsp-bridge-python-multi-lsp-server
        (cond ((and (executable-find "basedpyright-langserver")
                    (executable-find "ruff"))
               "basedpyright_ruff")
              ((and (executable-find "pyright-langserver")
                    (executable-find "ruff"))
               "pyright_ruff")
              (t nil)))

  ;; 本机没有 Markdown 语言服务器（vale-ls / marksman），
  ;; 让 Markdown 继续走 Tree-sitter，避免 lsp-bridge 报“找不到命令”。
  (setq lsp-bridge-default-mode-hooks
        (delq 'markdown-mode-hook lsp-bridge-default-mode-hooks))
  (setq acm-backend-capf-mode-hooks
        (delq 'markdown-mode-hook acm-backend-capf-mode-hooks))

  ;; 让全局模式跳过标记为 Eglot 的缓冲区
  (add-to-list 'lsp-bridge-enable-predicates #'my/lsp--bridge-allowed-p)
  (add-to-list 'lsp-bridge-enable-predicates #'my/lsp--buffer-size-ok-p)
  (global-lsp-bridge-mode)
  (add-hook 'lsp-bridge-mode-hook #'my/lsp--bridge-mode-hook)
  (add-hook 'after-change-major-mode-hook #'my/lsp--turn-off-flycheck 'append))

;; ===========================================================================
;; Eglot（Emacs 内置，按需启用）
;; ===========================================================================
(use-package eglot
  :ensure nil
  :defer t
  :config
  (setq eglot-autoshutdown t
        eglot-events-buffer-config '(:size 0 :format full) ; 不保留庞大的事件日志
        eglot-confirm-server-edits nil)                     ; 服务端发起的改动不再二次确认
  ;; macOS 的文件描述符有限：只监听项目内文件，并限制 watch 数量，
  ;; 否则 pyright 注册 watcher 时会因 fd 耗尽失败并导致服务端退出。
  (setq eglot-watch-files-outside-project-root nil
        eglot-max-file-watches 512)
  ;; Eglot 默认没有 JSX 条目，这里补一个。
  (add-to-list 'eglot-server-programs
               '((rjsx-mode :language-id "javascriptreact")
                 . ("typescript-language-server" "--stdio"))))

(with-eval-after-load 'eglot
  (add-hook 'eglot-managed-mode-hook
            (lambda ()
              "Eglot 托管时恢复 Company、关闭 Flycheck（Flymake 负责诊断）。"
              (when (bound-and-true-p eglot--managed-mode)
                (when (bound-and-true-p flycheck-mode) (flycheck-mode -1))
                (when (fboundp 'company-mode) (company-mode 1))))))

;; 默认选择 Eglot 时，新打开的受支持编程文件自动启动它。
(defun my/lsp--maybe-ensure-eglot ()
  "仅在当前缓冲区选择 Eglot 时安排启动。"
  (when (and buffer-file-name
             (eq (or my/lsp-client-override my/lsp-default-client) 'eglot)
             (not (bound-and-true-p lsp-bridge-mode)))
    (eglot-ensure)))

(dolist (hook '(c-mode-hook c++-mode-hook python-mode-hook python-ts-mode-hook
                rust-mode-hook rust-ts-mode-hook go-mode-hook go-ts-mode-hook
                js-mode-hook js-ts-mode-hook rjsx-mode-hook typescript-mode-hook typescript-ts-mode-hook
                java-mode-hook java-ts-mode-hook))
  (add-hook hook #'my/lsp--maybe-ensure-eglot 'append))

;; ===========================================================================
;; 客户端切换
;; ===========================================================================
(defun my/lsp--shutdown-eglot ()
  "关闭当前缓冲区的 Eglot 服务（如果存在）。"
  (when (bound-and-true-p eglot--managed-mode)
    (let ((server (eglot-current-server)))
      (when server
        (condition-case err
            (eglot-shutdown server nil 1)
          (error (message "关闭 Eglot 失败：%s" (error-message-string err))))))))

;;;###autoload
(defun my/lsp-use-bridge ()
  "当前缓冲区改用 lsp-bridge。"
  (interactive)
  (unless (fboundp 'lsp-bridge-mode)
    (user-error "lsp-bridge 未安装，运行 M-x my/lsp-show-install-guide"))
  (my/lsp--shutdown-eglot)
  (setq-local my/lsp-client-override 'lsp-bridge)
  (lsp-bridge-mode 1)
  (message "LSP：%s 使用 lsp-bridge" (buffer-name)))

;;;###autoload
(defun my/lsp-use-eglot ()
  "当前缓冲区改用 Eglot。"
  (interactive)
  (require 'eglot)
  (unless (seq-find (lambda (entry)
                      (let ((modes (car entry)))
                        (if (listp modes)
                            (memq major-mode modes)
                          (eq major-mode modes))))
                    eglot-server-programs)
    (user-error "Eglot 没有为 %s 配置语言服务器" major-mode))
  (when (bound-and-true-p lsp-bridge-mode)
    (ignore-errors (lsp-bridge-mode -1)))
  (setq-local my/lsp-client-override 'eglot)
  (condition-case err
      (eglot-ensure)
    (error (message "Eglot 启动失败：%s" (error-message-string err))))
  (message "LSP：%s 使用 Eglot" (buffer-name)))

;;;###autoload
(defun my/lsp-toggle-client ()
  "在当前缓冲区切换 lsp-bridge 与 Eglot。"
  (interactive)
  (if (eq (my/lsp-client-here) 'eglot)
      (my/lsp-use-bridge)
    (my/lsp-use-eglot)))

;;;###autoload
(defun my/lsp-set-default-client (client)
  "设置新缓冲区的默认 LSP 客户端 CLIENT，并提示重启现有连接。"
  (interactive
   (list (intern (completing-read "默认 LSP 客户端: "
                                  '("lsp-bridge" "eglot") nil t nil nil
                                  (symbol-name my/lsp-default-client)))))
  (setq my/lsp-default-client client)
  (message "默认 LSP 客户端已设为 %s；运行 M-x my/lsp-restart-clients 重连已打开的缓冲区"
           client))

;;;###autoload
(defun my/lsp-restart-clients ()
  "断开所有 LSP 连接，并按当前默认客户端重新连接已打开文件的缓冲区。"
  (interactive)
  (when (fboundp 'eglot-shutdown-all)
    (ignore-errors (eglot-shutdown-all)))
  (when (fboundp 'lsp-bridge-kill-process)
    (ignore-errors (lsp-bridge-kill-process)))

  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (when (bound-and-true-p lsp-bridge-mode)
        (ignore-errors (lsp-bridge-mode -1)))
      (kill-local-variable 'my/lsp-client-override)))

  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (when (and buffer-file-name (derived-mode-p 'prog-mode))
        (condition-case err
            (if (eq my/lsp-default-client 'eglot)
                (my/lsp-use-eglot)
              (my/lsp-use-bridge))
          (error (message "重连 %s 失败：%s" (buffer-name) (error-message-string err)))))))
  (message "LSP 客户端已按默认值（%s）重连" my/lsp-default-client))

;; ===========================================================================
;; 统一按键：按当前客户端分发
;; ===========================================================================
(defvar my/lsp-bridge-last-auto-restart 0
  "最近一次自动重连 lsp-bridge 的时间，避免连续重复启动。")

(defun my/lsp-bridge-recover-for-definition ()
  "尝试恢复停止的本地 lsp-bridge，并提示用户稍后重试。"
  (let ((starting (and (boundp 'lsp-bridge-internal-process)
                       (processp lsp-bridge-internal-process)
                       (process-live-p lsp-bridge-internal-process))))
    (cond
     (starting
      (message "语言服务正在连接，请稍后再按 M-."))
     ((< (- (float-time) my/lsp-bridge-last-auto-restart) 15)
      (message "语言服务正在重连；请稍后再按 M-.，或按 C-c l ? 查看状态"))
     ((fboundp 'lsp-bridge-restart-process)
      (setq my/lsp-bridge-last-auto-restart (float-time))
      (condition-case err
          (progn
            (lsp-bridge-restart-process)
            (message "正在重新连接语言服务，请稍后再按 M-."))
        (error
         (message "语言服务重连失败：%s；可用 M-x my/lsp-doctor 检查"
                  (error-message-string err)))))
     (t
      (message "语言服务未运行；可用 M-x my/lsp-doctor 检查")))))

(defun my/lsp-find-definition ()
  "跳转定义：优先当前 LSP 客户端；Dired 中直接打开文件。"
  (interactive)
  (cond
   ((derived-mode-p 'dired-mode)
    (call-interactively #'dired-find-file))
   ;; Eglot 和其他 xref 后端都使用相同入口，不按语言名分支。
   ((bound-and-true-p eglot--managed-mode)
    (call-interactively #'xref-find-definitions))
   ;; 本地 bridge 意外退出时仅尝试重连，不自动修改或安装项目依赖。
   ((and (bound-and-true-p lsp-bridge-mode)
         (not (and (fboundp 'acm-is-elisp-mode-p) (acm-is-elisp-mode-p)))
         (not (and (fboundp 'lsp-bridge-is-remote-file) (lsp-bridge-is-remote-file)))
         (fboundp 'lsp-bridge-process-live-p)
         (not (lsp-bridge-process-live-p)))
    (my/lsp-bridge-recover-for-definition))
   ((and (bound-and-true-p lsp-bridge-mode)
         (or (and (fboundp 'acm-is-elisp-mode-p) (acm-is-elisp-mode-p))
             (and (fboundp 'lsp-bridge-call-file-api-p)
                  (lsp-bridge-call-file-api-p))))
    (call-interactively #'lsp-bridge-find-def))
   (t
    (call-interactively #'xref-find-definitions))))

(defun my/lsp-find-references ()
  "查找引用：优先当前 LSP 客户端。"
  (interactive)
  (if (bound-and-true-p lsp-bridge-mode)
      (call-interactively #'lsp-bridge-find-references)
    (call-interactively #'xref-find-references)))

(defun my/lsp-go-back ()
  "返回跳转前的位置。
lsp-bridge 使用自己的 mark ring，其余情况回退到 `xref-go-back'。"
  (interactive)
  (if (and (bound-and-true-p lsp-bridge-mode)
           (bound-and-true-p lsp-bridge-mark-ring))
      (call-interactively #'lsp-bridge-find-def-return)
    (call-interactively #'xref-go-back)))

(defun my/lsp-find-implementation ()
  "查找实现（自动选择客户端）。"
  (interactive)
  (if (eq (my/lsp-client-here) 'lsp-bridge)
      (call-interactively #'lsp-bridge-find-impl)
    (call-interactively #'eglot-find-implementation)))

(defun my/lsp-rename ()
  "重命名符号（自动选择客户端）。"
  (interactive)
  (if (eq (my/lsp-client-here) 'lsp-bridge)
      (call-interactively #'lsp-bridge-rename)
    (call-interactively #'eglot-rename)))

(defun my/lsp-code-action ()
  "触发代码动作（自动选择客户端）。"
  (interactive)
  (if (eq (my/lsp-client-here) 'lsp-bridge)
      (call-interactively #'lsp-bridge-code-action)
    (call-interactively #'eglot-code-actions)))

(defun my/lsp-documentation ()
  "查看光标处文档（自动选择客户端）。"
  (interactive)
  (if (eq (my/lsp-client-here) 'lsp-bridge)
      (call-interactively #'lsp-bridge-popup-documentation)
    (call-interactively #'eldoc-doc-buffer)))

(defun my/lsp-next-diagnostic ()
  "跳到下一个诊断。"
  (interactive)
  (if (eq (my/lsp-client-here) 'lsp-bridge)
      (call-interactively #'lsp-bridge-diagnostic-jump-next)
    (call-interactively #'flymake-goto-next-error)))

(defun my/lsp-prev-diagnostic ()
  "跳到上一个诊断。"
  (interactive)
  (if (eq (my/lsp-client-here) 'lsp-bridge)
      (call-interactively #'lsp-bridge-diagnostic-jump-prev)
    (call-interactively #'flymake-goto-prev-error)))

(defun my/lsp-imenu ()
  "显示当前文件的符号列表。"
  (interactive)
  (if (and (eq (my/lsp-client-here) 'lsp-bridge)
           (require 'lsp-bridge-imenu nil t)
           (commandp 'lsp-bridge-imenu))
      (progn
        ;; lsp-bridge 的异步文档符号结果通过 Consult 显示在底部。
        (setq lsp-bridge-imenu-function
              (if (commandp 'consult-imenu) 'consult-imenu 'imenu))
        (call-interactively #'lsp-bridge-imenu))
    (call-interactively (if (commandp 'consult-imenu) #'consult-imenu #'imenu))))

(defun my/lsp-format ()
  "格式化当前文件或选区。"
  (interactive)
  (if (eq (my/lsp-client-here) 'lsp-bridge)
      (call-interactively #'lsp-bridge-auto-format-code)
    (call-interactively #'eglot-format)))

(defvar my/lsp-map
  (let ((map (make-sparse-keymap)))
    (keymap-set map "g" #'my/lsp-find-definition)
    (keymap-set map "f" #'my/lsp-find-references)
    (keymap-set map "i" #'my/lsp-find-implementation)
    (keymap-set map "r" #'my/lsp-rename)
    (keymap-set map "a" #'my/lsp-code-action)
    (keymap-set map "d" #'my/lsp-documentation)
    (keymap-set map "n" #'my/lsp-next-diagnostic)
    (keymap-set map "p" #'my/lsp-prev-diagnostic)
    (keymap-set map "m" #'my/lsp-imenu)
    (keymap-set map "F" #'my/lsp-format)
    (keymap-set map "t" #'my/lsp-toggle-client)
    (keymap-set map "e" #'my/lsp-use-eglot)
    (keymap-set map "b" #'my/lsp-use-bridge)
    (keymap-set map "D" #'my/lsp-set-default-client)
    (keymap-set map "R" #'my/lsp-restart-clients)
    (keymap-set map "?" #'my/lsp-status)
    map)
  "C-c l 前缀下与 LSP 相关的按键。")

(global-set-key (kbd "C-c l") my/lsp-map)

;; 标准的跳转键也交给同一套分发逻辑，M-. 不再依赖 xref backend。
(global-set-key (kbd "M-.") #'my/lsp-find-definition)
(global-set-key (kbd "M-,") #'my/lsp-go-back)
(global-set-key (kbd "M-?") #'my/lsp-find-references)

;; 新文件首次触发 LSP 请求前，bridge 可能尚未创建对应语言服务器。
;; 使用一次轻量光标通知触发初始化，避免状态栏一直显示等待。
(defvar-local my/lsp-bridge-prime-timer nil)

(defun my/lsp-bridge-prime-buffer (buffer attempt)
  "为 BUFFER 触发服务器初始化；bridge 尚未启动时最多重试 ATTEMPT 次。"
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (setq my/lsp-bridge-prime-timer nil)
      (when (and (bound-and-true-p lsp-bridge-mode)
                 buffer-file-name (not (file-remote-p buffer-file-name))
                 (file-exists-p buffer-file-name)
                 (not (bound-and-true-p acm-backend-lsp-server-names)))
        (cond
         ((and (fboundp 'lsp-bridge-call-file-api-p)
               (lsp-bridge-call-file-api-p)
               (fboundp 'lsp-bridge--position))
          (lsp-bridge-call-file-api "change_cursor" (lsp-bridge--position)))
         ((and (< attempt 15)
               (or (not (fboundp 'lsp-bridge-process-live-p))
                   (not (lsp-bridge-process-live-p))))
          (setq my/lsp-bridge-prime-timer
                (run-with-timer 1 nil #'my/lsp-bridge-prime-buffer
                                buffer (1+ attempt)))))))))

(defun my/lsp-bridge-schedule-prime ()
  "启用 bridge 时安排一次轻量的服务器初始化。"
  (when (timerp my/lsp-bridge-prime-timer)
    (cancel-timer my/lsp-bridge-prime-timer))
  (setq my/lsp-bridge-prime-timer nil)
  (when (and (bound-and-true-p lsp-bridge-mode) buffer-file-name)
    (setq my/lsp-bridge-prime-timer
          (run-with-timer 1 nil #'my/lsp-bridge-prime-buffer (current-buffer) 0))))

(add-hook 'lsp-bridge-mode-hook #'my/lsp-bridge-schedule-prime)
;; 重载本模块时处理已经显示的文件，不改动其他缓冲区。
(dolist (window (window-list))
  (with-current-buffer (window-buffer window)
    (when (bound-and-true-p lsp-bridge-mode)
      (my/lsp-bridge-schedule-prime))))

;; ===========================================================================
;; 状态栏：显示定义跳转的客户端状态，不在重绘时发起 LSP 请求。
;; ===========================================================================
(defun my/definition-status ()
  "返回当前缓冲区的定义跳转客户端状态。"
  (cond
   ((not (and buffer-file-name
              (or (derived-mode-p 'prog-mode)
                  (bound-and-true-p eglot--managed-mode)
                  (bound-and-true-p lsp-bridge-mode)))) nil)
   ((bound-and-true-p eglot--managed-mode)
    (condition-case nil
        (let ((server (eglot-current-server)))
          (cond
           ((not (and server (jsonrpc-running-p server))) 'offline)
           ((not (eglot-server-capable :definitionProvider)) 'unsupported)
           (t 'eglot-ready)))
      (error 'offline)))
   ((bound-and-true-p lsp-bridge-mode)
    (cond
     ((not (and (fboundp 'lsp-bridge-process-live-p)
                (lsp-bridge-process-live-p))) 'offline)
     ((and (local-variable-p 'acm-backend-lsp-server-command-exist)
           (not (bound-and-true-p acm-backend-lsp-server-command-exist))) 'missing)
     ((bound-and-true-p acm-backend-lsp-server-names) 'bridge-attached)
     (t 'starting)))
   (t 'xref)))

(defun my/definition-mode-line ()
  "生成 M-. 状态栏文字；不保证具体符号能找到定义。"
  (when-let* ((status (my/definition-status))
              (details
               (alist-get status
                          '((eglot-ready "M. LSP" success
                                         "Eglot 已连接，服务器声明支持定义跳转；结果取决于符号和项目索引。")
                            (bridge-attached "M. LSP" success
                                             "lsp-bridge 已关联服务器；不代表索引完成或具体符号可跳转。")
                            (starting "M. 等待" warning
                                      "lsp-bridge 已启动，尚未确认当前文件的服务器关联。")
                            (offline "M. 离线" error
                                     "LSP 客户端未连接；可用 C-c l ? 检查状态。")
                            (missing "M. 缺程序" error
                                     "语言服务器程序不可用；请检查 PATH 和 LSP 自检。")
                            (unsupported "M. 不支持" warning
                                         "Eglot 服务器没有声明支持定义跳转。")
                            (xref "M. xref" shadow
                                  "使用 Emacs xref 后端；能否跳转取决于当前模式和索引。")))))
    (propertize (concat " " (nth 0 details) " ")
                'face (nth 1 details)
                'help-echo (nth 2 details))))

(let ((entry '(:eval (my/definition-mode-line))))
  (unless (member entry (default-value 'mode-line-misc-info))
    (set-default 'mode-line-misc-info
                 (append (default-value 'mode-line-misc-info) (list entry)))))

(defun my/lsp-refresh-definition-indicator (&rest _)
  "在异步服务器状态变化时刷新状态栏。"
  (force-mode-line-update t))

(add-hook 'lsp-bridge-mode-hook #'my/lsp-refresh-definition-indicator)
(add-hook 'eglot-managed-mode-hook #'my/lsp-refresh-definition-indicator)
(dolist (function '(lsp-bridge-set-server-names lsp-bridge--turn-off-lsp-feature))
  (when (and (fboundp function)
             (not (advice-member-p #'my/lsp-refresh-definition-indicator function)))
    (advice-add function :after #'my/lsp-refresh-definition-indicator)))

;; 空闲时检查当前文件的连接状态，不主动发请求、不自动重启。
(defcustom my/lsp-watch-enabled t
  "是否在空闲时检查当前文件的 lsp-bridge 状态。"
  :type 'boolean :group 'my-lsp)

(defcustom my/lsp-watch-interval 20
  "空闲检查间隔，单位为秒。"
  :type 'integer :group 'my-lsp)

(defcustom my/lsp-watch-starting-timeout 120
  "等待服务器关联多久后提示，单位为秒。"
  :type 'integer :group 'my-lsp)

(defvar my/lsp-watch-timer nil "空闲状态检查计时器。")
(defvar-local my/lsp-watch-observed-state nil)
(defvar-local my/lsp-watch-observed-since nil)
(defvar-local my/lsp-watch-reported-state nil)

(defun my/lsp-watch-check ()
  "检查当前文件的 bridge 状态，并对持续异常只提示一次。"
  (unless (or (active-minibuffer-window) (minibufferp))
    (let* ((buffer (window-buffer (selected-window)))
           (now (float-time)))
      (when (buffer-live-p buffer)
        (with-current-buffer buffer
          (let* ((eligible
                  (and my/lsp-watch-enabled
                       (bound-and-true-p lsp-bridge-mode)
                       buffer-file-name
                       (not (file-remote-p buffer-file-name))
                       (fboundp 'lsp-bridge-has-lsp-server-p)
                       (ignore-errors (lsp-bridge-has-lsp-server-p))))
                 (state (and eligible (my/definition-status)))
                 (problem (and (memq state '(offline missing starting)) state))
                 (delay (if (eq state 'starting)
                            my/lsp-watch-starting-timeout
                          my/lsp-watch-interval)))
            (unless (eq problem my/lsp-watch-observed-state)
              (setq my/lsp-watch-observed-state problem
                    my/lsp-watch-observed-since now
                    my/lsp-watch-reported-state nil))
            (when (and problem my/lsp-watch-observed-since
                       (not (eq problem my/lsp-watch-reported-state))
                       (>= (- now my/lsp-watch-observed-since) delay))
              (setq my/lsp-watch-reported-state problem)
              (message
               "%s：%s；重连按 C-c l R，自检用 M-x my/lsp-doctor"
               (buffer-name buffer)
               (pcase problem
                 ('offline "lsp-bridge 未连接")
                 ('missing "找不到语言服务器程序")
                 ('starting "语言服务器长时间未关联"))))))))))

(defun my/lsp-watch-start ()
  "按照当前配置启动或关闭状态检查。"
  (interactive)
  (when (timerp my/lsp-watch-timer) (cancel-timer my/lsp-watch-timer))
  (setq my/lsp-watch-timer nil)
  (when my/lsp-watch-enabled
    (setq my/lsp-watch-timer
          (run-with-idle-timer (max 1 my/lsp-watch-interval)
                               t #'my/lsp-watch-check))))

(my/lsp-watch-start)

;; ===========================================================================
;; 状态与自检
;; ===========================================================================
;;;###autoload
(defun my/lsp-status ()
  "显示当前缓冲区的 LSP 状态。"
  (interactive)
  (message "LSP 默认=%s 当前=%s | bridge 进程=%s | Eglot=%s"
           my/lsp-default-client
           (my/lsp-client-here)
           (if (and (fboundp 'lsp-bridge-process-live-p)
                    (lsp-bridge-process-live-p))
               "运行中" "未启动")
           (if (bound-and-true-p eglot--managed-mode)
               (or (and (fboundp 'eglot-current-server)
                        (let ((server (eglot-current-server)))
                          (and server (eglot--server-name server))))
                   "已托管")
             "未托管")))

(defun my/lsp--check-python-deps ()
  "检查 lsp-bridge 的 Python 依赖是否齐全。"
  (if (not (file-executable-p my/lsp-bridge-python))
      "解释器不存在（先运行 scripts/setup-lsp-bridge.sh）"
    (with-temp-buffer
      (let ((status (call-process my/lsp-bridge-python nil t nil
                                  "-c"
                                  "import epc,orjson,packaging,sexpdata,six,paramiko,rapidfuzz,watchdog")))
        (if (eql status 0)
            "依赖齐全"
          (format "缺少依赖：%s" (string-trim (buffer-string))))))))

;;;###autoload
(defun my/lsp-doctor ()
  "生成 LSP 环境自检报告。"
  (interactive)
  (let ((rows nil)
        (servers '("pyright-langserver" "rust-analyzer" "clangd"
                   "gopls" "typescript-language-server")))
    (push (format "默认客户端：%s" my/lsp-default-client) rows)
    (push (format "当前缓冲区：%s（%s）"
                  (buffer-name) (my/lsp-client-here))
          rows)
    (when buffer-file-name
      (push (format "项目根目录：%s"
                    (or (my/lsp-project-root buffer-file-name) "（未识别）"))
            rows))
    (push (format "lsp-bridge 目录：%s %s"
                  my/lsp-bridge-directory
                  (if (file-directory-p my/lsp-bridge-directory) "存在" "缺失"))
          rows)
    (push (format "Python：%s（%s）"
                  my/lsp-bridge-python (my/lsp--check-python-deps))
          rows)
    (dolist (server servers)
      (push (format "语言服务器 %-26s %s"
                    server (or (executable-find server) "未安装"))
            rows))
    (with-current-buffer (get-buffer-create "*LSP 自检*")
      (erase-buffer)
      (insert "LSP 自检报告\n=============\n\n")
      (dolist (row (nreverse rows))
        (insert row "\n"))
      (insert "\n快捷键：C-c l t 切换客户端，C-c l ? 查看状态。\n")
      (special-mode)
      (goto-char (point-min)))
    (display-buffer "*LSP 自检*")))

;;;###autoload
(defun my/lsp-show-install-guide ()
  "显示 lsp-bridge 的安装方式。"
  (interactive)
  (message "在 ~/.emacs.d 下执行：bash scripts/setup-lsp-bridge.sh（会创建 var/lsp-bridge-venv 并克隆 lsp-bridge）"))

(provide 'init-lsp)
;;; init-lsp.el ends here
