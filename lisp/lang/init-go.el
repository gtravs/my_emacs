;;; init-go.el --- Go -*- lexical-binding: t -*-

;;; Commentary:

;; Go 使用 Tab 缩进；gopls 由 lsp-bridge 自动拉起。

;;; Code:

(use-package go-mode
  :ensure t
  :mode "\\.go\\'"
  :hook (go-mode . (lambda ()
                     (setq tab-width 4
                           indent-tabs-mode t))))

(provide 'init-go)
;;; init-go.el ends here
