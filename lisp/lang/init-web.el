;;; init-web.el --- JavaScript / TypeScript / Vue -*- lexical-binding: t -*-

;;; Commentary:

;; 前端相关模式与格式化：
;;   - typescript-mode：.ts
;;   - rjsx-mode：.jsx/.tsx
;;   - vue-mode：.vue
;;   - prettier-js：保存时格式化
;;   - add-node-modules-path：把项目的 node_modules/.bin 加入 PATH
;;
;; 语言智能来自 lsp-bridge 的 typescript-language-server。

;;; Code:

(use-package typescript-mode
  :ensure t
  :mode "\\.ts\\'"
  :hook (typescript-mode . (lambda ()
                             (setq indent-tabs-mode nil
                                   tab-width 2
                                   typescript-indent-level 2)
                             (subword-mode 1))))

;; 语法高亮（老版 tree-sitter 包，补齐 JSX/TSX 的着色）
(use-package tree-sitter
  :ensure t
  :config
  (global-tree-sitter-mode)
  (add-hook 'tree-sitter-after-on-hook #'tree-sitter-hl-mode))

(use-package tree-sitter-langs
  :ensure t
  :after tree-sitter)

(use-package rjsx-mode
  :ensure t
  :mode ("\\.jsx\\'" "\\.tsx\\'")
  :hook (rjsx-mode . (lambda ()
                       (setq js-indent-level 2
                             js-switch-indent-offset 2))))

(use-package vue-mode
  :ensure t
  :mode "\\.vue\\'"
  :hook (vue-mode . (lambda ()
                      (setq indent-tabs-mode nil
                            tab-width 2)
                      (subword-mode 1)))
  :config
  (setq vue-modes '((vue-html-mode html-mode)
                    (vue-style-mode css-mode)
                    (vue-script-mode js-mode))))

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

(provide 'init-web)
;;; init-web.el ends here
