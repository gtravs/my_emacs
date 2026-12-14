;;; init-completion.el --- 补全与候选：Vertico / Consult / Company / YASnippet -*- lexical-binding: t -*-

;;; Commentary:

;; 两套补全各司其职：
;;   - minibuffer 候选（M-x、找文件、切换缓冲区）→ Vertico + Consult
;;   - 缓冲区内的代码补全 → lsp-bridge 的 acm（见 init-lsp.el）；
;;     没有 LSP 的模式仍由 Company 负责。
;;
;; 候选界面复用当前主题，无须图形子窗口。

;;; Code:

;; ===========================================================================
;; 底部候选列表：终端与图形界面使用相同交互
;; ===========================================================================
;; 支持在已有会话中重载：关闭先前启用的 Ivy 前端及其命令重映射。
(dolist (mode '(counsel-mode ivy-mode ivy-rich-mode all-the-icons-ivy-rich-mode ivy-posframe-mode))
  (when (and (fboundp mode) (boundp mode) (symbol-value mode))
    (funcall mode -1)))

(use-package vertico
  :ensure t
  :demand t
  :init
  (setq vertico-count 9
        vertico-resize t
        vertico-cycle t
        enable-recursive-minibuffers t)
  :config (vertico-mode 1))

(use-package orderless
  :ensure t
  :demand t
  :init
  (setq completion-styles '(orderless basic)
        completion-category-defaults nil
        completion-category-overrides '((file (styles partial-completion basic)))))

(use-package marginalia
  :ensure t
  :demand t
  :config (marginalia-mode 1))

;; GUI Emacs 的 PATH 不一定包含终端里可用的 ripgrep。
(defcustom my/ripgrep-fallback-paths
  '("/opt/homebrew/bin/rg" "/usr/local/bin/rg" "~/.local/bin/rg"
    "~/.cargo/bin/rg"
    "/Applications/ChatGPT.app/Contents/Resources/codex-cli/codex-path/rg")
  "在 Emacs 的 PATH 找不到 rg 时，依次检查的可执行文件。"
  :type '(repeat file) :group 'external)

(defun my/consult-ripgrep (arg)
  "搜索项目；需要时使用已安装的 rg。前缀 ARG 用于选择搜索位置。"
  (interactive "P")
  (let* ((rg (or (executable-find "rg")
                 (seq-find #'file-executable-p
                           (mapcar #'expand-file-name my/ripgrep-fallback-paths))))
         (directory (and rg (file-name-directory rg))))
    (unless rg
      (user-error "找不到 ripgrep (rg)：请安装 ripgrep，或在 my/ripgrep-fallback-paths 中添加路径"))
    ;; Consult 会通过子进程和 shell 调用 rg；两者都需要该路径。
    (let ((exec-path (cons directory exec-path))
          (process-environment (copy-sequence process-environment)))
      (setenv "PATH" (concat directory path-separator (or (getenv "PATH") "")))
      (consult-ripgrep arg))))

(defcustom my/file-search-directory (if (eq system-type 'darwin) "/" "~/")
  "C-c s f 默认的文件名搜索范围。"
  :type 'directory :group 'convenience)

(defun my/search-files (choose-directory)
  "实时搜索文件名；前缀参数 CHOOSE-DIRECTORY 可选择搜索范围。"
  (interactive "P")
  (let* ((directory (file-name-as-directory
                     (expand-file-name
                      (if choose-directory
                          (read-directory-name "搜索文件的目录: " my/file-search-directory nil t)
                        my/file-search-directory))))
         (spotlight (and (eq system-type 'darwin)
                         (not (file-remote-p directory))
                         (file-executable-p "/usr/bin/mdfind"))))
    (unless (file-directory-p directory)
      (user-error "搜索目录不存在：%s" directory))
    (require 'consult)
    ;; 不需要先输入 #；两字符的后缀（如 .c）也可以直接搜索。
    (let ((consult-async-split-style 'none)
          (consult-async-min-input 2))
      (if spotlight
          ;; 和统一启动器使用同一个文件名搜索后端，保留真实后缀匹配。
          (progn
            (unless (fboundp 'my/launcher-build-file-search)
              (require 'init-launcher))
            (when-let* ((file (consult--find "搜索文件名或后缀："
                                             (lambda (input)
                                               (my/launcher-build-file-search directory input))
                                             nil)))
              (find-file file)))
        ;; 非 macOS 或远程目录使用 find；包含隐藏文件和被忽略的文件。
        (let ((consult-find-args "find . -type f"))
          (consult-find directory))))))

(use-package consult
  :ensure t
  :demand t
  :bind (("C-s" . consult-line)
         ("C-x b" . consult-buffer)
         ("M-y" . consult-yank-pop)
         ("C-c s p" . my/consult-ripgrep)
         ("C-c s f" . my/search-files))
  :init
  ;; M-x 和 C-x C-f 使用 Emacs 原生命令，由 Vertico 展示候选。
  (global-set-key (kbd "M-x") #'execute-extended-command)
  (global-set-key (kbd "C-x C-f") #'find-file)
  (global-set-key (kbd "C-r") #'isearch-backward))

;; ===========================================================================
;; Company：无 LSP 时的缓冲区补全
;; ===========================================================================
;; lsp-bridge 启用时会自动关闭 Company（见 init-lsp.el），避免两个候选框打架。
(use-package company
  :ensure t
  :hook (after-init . global-company-mode)
  :bind ("C-c TAB" . company-complete)
  :config
  (setq company-minimum-prefix-length 2
        company-idle-delay 0.25
        company-tooltip-limit 10
        company-selection-wrap-around t
        company-backends
        '((company-capf :with company-yasnippet)
          company-files
          company-keywords
          company-clang
          company-dabbrev)))

;; ===========================================================================
;; YASnippet：代码片段（lsp-bridge 也依赖它）
;; ===========================================================================
(use-package yasnippet
  :ensure t
  :config
  (yas-global-mode 1))

(provide 'init-completion)
;;; init-completion.el ends here
