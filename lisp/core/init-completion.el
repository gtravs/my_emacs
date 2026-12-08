;;; init-completion.el --- 补全与候选：Ivy / Company / YASnippet -*- lexical-binding: t -*-

;;; Commentary:

;; 两套补全各司其职：
;;   - minibuffer 候选（M-x、找文件、切换缓冲区）→ Ivy 系列
;;   - 缓冲区内的代码补全 → lsp-bridge 的 acm（见 init-lsp.el）；
;;     没有 LSP 的模式仍由 Company 负责。
;;
;; 颜色相关的 face 统一放在 lisp/local/custom.el，避免与主题互相覆盖。

;;; Code:

;; ===========================================================================
;; Ivy：minibuffer 补全框架
;; ===========================================================================
(use-package ivy
  :ensure t
  :config
  (setq ivy-use-virtual-buffers t
        enable-recursive-minibuffers t
        ivy-re-builders-alist '((t . ivy--regex-ignore-order))
        ivy-initial-inputs-alist nil
        ivy-height 15
        ivy-count-format "(%d/%d) ")
  (ivy-mode 1))

;; ===========================================================================
;; Counsel / Swiper：Ivy 之上的命令与搜索
;; ===========================================================================
(use-package counsel
  :ensure t
  :after ivy
  :config
  (global-set-key (kbd "M-x") #'counsel-M-x)
  (setq counsel-find-file-ignore-regexp "\\(?:^[#.]\\)\\|\\(?:[#~]$\\)\\|\\(?:^Icon?\\)"))

(use-package swiper
  :ensure t
  :bind (("C-s" . swiper)
         ("C-r" . swiper-backward))
  :config
  (setq swiper-action-recenter t
        swiper-include-line-number-in-search t))

;; ===========================================================================
;; Ivy 的视觉增强
;; ===========================================================================
(use-package ivy-rich
  :ensure t
  :after (ivy all-the-icons)
  :init
  (ivy-rich-mode 1)
  :config
  (setq ivy-rich-display-transformers-list
        '(ivy-switch-buffer
          (:columns
           ((all-the-icons-ivy-rich-buffer-icon)
            (ivy-rich-candidate (:width 0.3))
            (ivy-rich-switch-buffer-project (:width 0.2 :face success))
            (ivy-rich-switch-buffer-path (:width 0.4 :face font-lock-comment-face))
            (ivy-rich-switch-buffer-size (:width 7 :face font-lock-constant-face))
            (ivy-rich-switch-buffer-mode (:width 0.12 :face font-lock-type-face))
            (ivy-rich-switch-buffer-indicator (:width 0.1 :face error)))
           :predicate
           (lambda (cand) (get-buffer cand)))
          counsel-M-x
          (:columns
           ((all-the-icons-ivy-rich-function-icon)
            (ivy-rich-candidate (:width 0.4))
            (ivy-rich-counsel-function-docstring (:width 0.6 :face font-lock-doc-face)))
           :predicate
           (lambda (cand) (fboundp (intern cand))))))
  (setq ivy-rich-project-root-cache-mode t
        ivy-rich-path-style 'abbrev))

(use-package all-the-icons-ivy-rich
  :ensure t
  :after (ivy-rich all-the-icons)
  :init
  (all-the-icons-ivy-rich-mode 1)
  :config
  (setq all-the-icons-ivy-rich-icon-size 1.0))

(use-package marginalia
  :ensure t
  :after ivy
  :init
  (marginalia-mode 1)
  :config
  (setq marginalia-annotators
        '(marginalia-annotators-heavy marginalia-annotators-light nil)))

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
