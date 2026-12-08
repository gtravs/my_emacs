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
(declare-function lsp-bridge-imenu "lsp-bridge" ())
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
(defun my/lsp-find-definition ()
  "跳转定义（自动选择客户端）。"
  (interactive)
  (if (eq (my/lsp-client-here) 'lsp-bridge)
      (call-interactively #'lsp-bridge-find-def)
    (call-interactively #'xref-find-definitions)))

(defun my/lsp-find-references ()
  "查找引用（自动选择客户端）。"
  (interactive)
  (if (eq (my/lsp-client-here) 'lsp-bridge)
      (call-interactively #'lsp-bridge-find-references)
    (call-interactively #'xref-find-references)))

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
  (if (eq (my/lsp-client-here) 'lsp-bridge)
      (call-interactively #'lsp-bridge-imenu)
    (call-interactively #'imenu)))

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
