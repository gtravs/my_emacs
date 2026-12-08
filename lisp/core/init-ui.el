;;; init-ui.el --- 字体、主题、模式行与标签栏 -*- lexical-binding: t -*-

;;; Commentary:

;; 外观相关的设置集中在这里，方便整体换主题。
;; 依赖：init-dired 已定义 `my/dired-preview-buffer'（标签栏会读取它）。

;;; Code:

;; 由 init-dired 定义；这里提前声明，便于字节编译与加载顺序调整。
(defvar my/dired-preview-buffer)

;; ===========================================================================
;; 字体与初始窗口
;; ===========================================================================
(when (display-graphic-p)
  (when (member "Hack Nerd Font" (font-family-list))
    (set-frame-font "Hack Nerd Font-14" nil t)))

(add-to-list 'default-frame-alist '(width . 90))
(add-to-list 'default-frame-alist '(height . 55))

;; ===========================================================================
;; 行号
;; ===========================================================================
(require 'display-line-numbers)

(global-display-line-numbers-mode 1)
(setq display-line-numbers-type 'relative)

;; ===========================================================================
;; 模式行
;; ===========================================================================
(use-package doom-modeline
  :ensure t
  :init (setq doom-modeline-icon nil)
  :hook (after-init . doom-modeline-mode)
  :config (setq doom-modeline-height 25))

;; ===========================================================================
;; 标签栏：只显示真正的文件缓冲区
;; ===========================================================================
(defun my/file-tab-hidden-p (buffer)
  "仅在文件缓冲区显示文件标签。"
  (not (buffer-file-name buffer)))

(defun my/file-tab-buffers ()
  "只把访问文件的缓冲区加入标签列表。"
  (seq-filter (lambda (buffer)
                (and (buffer-file-name buffer)
                     (not (buffer-local-value 'my/dired-preview-buffer buffer))))
              (buffer-list)))

(defun my/file-tab-group ()
  "将已打开文件放在同一标签组。"
  '("文件"))

(use-package centaur-tabs
  :ensure t
  :demand t
  :init
  (setq centaur-tabs-set-icons nil
        centaur-tabs-set-modified-marker t
        centaur-tabs-cycle-scope 'tabs)
  :config
  (setq centaur-tabs-hide-tab-function   #'my/file-tab-hidden-p
        centaur-tabs-buffer-list-function #'my/file-tab-buffers
        centaur-tabs-buffer-groups-function #'my/file-tab-group)
  (centaur-tabs-mode 1)
  :bind (("C-c t p" . centaur-tabs-backward)
         ("C-c t n" . centaur-tabs-forward)))

;; ===========================================================================
;; 图标
;; ===========================================================================
(use-package all-the-icons
  :ensure t
  :if (display-graphic-p))

;; ===========================================================================
;; 主题
;; ===========================================================================
(use-package ef-themes
  :ensure t
  :demand t
  :init
  ;; 表格、代码块使用等宽字体，保证对齐
  (setq modus-themes-mixed-fonts t)
  ;; 标题层级：1 级可变宽体，其余等宽
  (setq modus-themes-headings
        '((1 . (variable-pitch light 1.9))
          (2 . (variable-pitch bold 1.6))
          (t . (monospace 1.2))))
  :config
  (mapc #'disable-theme custom-enabled-themes)
  (load-theme 'ef-bio :no-confirm))

(provide 'init-ui)
;;; init-ui.el ends here
