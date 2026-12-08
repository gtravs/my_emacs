;;; init-markdown.el --- Markdown 编辑与即时预览 -*- lexical-binding: t -*-

;;; Commentary:

;; Emacs 31 自带 markdown-ts-mode（Tree-sitter），优先使用；
;; 支持时启用 markdown-ts-appear-mode 即时标记显示。
;; flymd 提供浏览器实时预览（C-c C-v 等命令由 flymd 自身绑定）。

;;; Code:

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

(use-package flymd
  :ensure t)

(provide 'init-markdown)
;;; init-markdown.el ends here
