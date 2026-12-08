;;; init-flycheck.el --- 语法检查 -*- lexical-binding: t -*-

;;; Commentary:

;; Flycheck 负责“非 LSP 缓冲区”的检查（例如保存时的语法/风格检查）。
;; lsp-bridge 与 Eglot 的缓冲区会由 init-lsp.el 自动关闭 Flycheck，
;; 诊断交给 LSP 自身，避免同一问题被报告两次。

;;; Code:

(use-package flycheck
  :ensure t
  :hook (after-init . global-flycheck-mode)
  :config
  (setq flycheck-check-syntax-automatically '(save mode-enabled)))

(use-package flycheck-rust
  :ensure t
  :after flycheck
  :hook (rust-mode . flycheck-rust-setup)
  :config
  (require 'flycheck-rust))

(provide 'init-flycheck)
;;; init-flycheck.el ends here
