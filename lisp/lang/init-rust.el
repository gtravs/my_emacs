;;; init-rust.el --- Rust -*- lexical-binding: t -*-

;;; Commentary:

;; rust-mode + cargo 命令集成；语言智能来自 lsp-bridge 的 rust-analyzer。
;; 保存时用 rustfmt（rust-format-on-save），LSP 的空闲格式化已在 init-lsp 关闭。

;;; Code:

(use-package rust-mode
  :ensure t
  :mode "\\.rs\\'"
  :hook (rust-mode . (lambda ()
                       (setq indent-tabs-mode nil
                             tab-width 4)
                       (subword-mode 1)))
  :config
  (setq rust-format-on-save t))

(use-package cargo
  :ensure t
  :hook (rust-mode . cargo-minor-mode))

(provide 'init-rust)
;;; init-rust.el ends here
