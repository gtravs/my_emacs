;;; init-cc.el --- C / C++ -*- lexical-binding: t -*-

;;; Commentary:

;; 只设置缩进风格；跳转、补全与诊断由 lsp-bridge（clangd）提供。

;;; Code:

(use-package cc-mode
  :ensure nil
  :hook ((c-mode c++-mode) . (lambda ()
                               (setq indent-tabs-mode nil
                                     tab-width 4
                                     c-basic-offset 4))))

(provide 'init-cc)
;;; init-cc.el ends here
