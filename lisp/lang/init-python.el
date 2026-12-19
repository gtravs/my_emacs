;;; init-python.el --- Python -*- lexical-binding: t -*-

;;; Commentary:

;; 缩进、虚拟环境与格式化。补全 / 跳转由 init-lsp.el 的 lsp-bridge 提供，
;; 不需要 lsp-mode 或 lsp-pyright。

;;; Code:

(use-package python
  :ensure nil
  :hook (python-mode . (lambda ()
                         (setq indent-tabs-mode nil
                               tab-width 4
                               python-indent-offset 4)
                         (subword-mode 1)))
  :config
  (when (executable-find "python3")
    (setq python-shell-interpreter "python3")))

;; S-Tab 固定用于文件标签切换，不允许 Python 模式的缩进命令覆盖它。
(with-eval-after-load 'python
  (define-key python-base-mode-map (kbd "<backtab>") #'tab-line-switch-to-prev-tab))

;; 虚拟环境：模式行显示当前 venv，C-c p v 切换
(use-package pyvenv
  :ensure t
  :hook (python-mode . pyvenv-mode)
  :config
  (setq pyvenv-mode-line-indicator
        '(pyvenv-virtual-env-name (" [venv:" pyvenv-virtual-env-name "] ")))
  :bind ("C-c p v" . pyvenv-workon))

;; 保存时格式化（只在系统里有 black 时启用）
(use-package blacken
  :ensure t
  :after python
  :hook (python-mode . (lambda ()
                         (when (executable-find (if (boundp 'blacken-executable)
                                                    blacken-executable
                                                  "black"))
                           (blacken-mode 1))))
  :config
  (setq blacken-line-length 88))

(provide 'init-python)
;;; init-python.el ends here
