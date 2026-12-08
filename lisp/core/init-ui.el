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
;; 标签栏：每个窗口独立（内置 tab-line）
;; ===========================================================================
;; centaur-tabs 是“全局一套标签”，两个分屏会显示同样的标签，关一个会影响另一个。
;; 内置 tab-line 按窗口记录自己的缓冲区历史，正好满足“每个分屏独立标签栏”。
(require 'tab-line)

(defun my/tab-line-tabs-window-files ()
  "只列当前窗口历史里“真正打开的文件”。
排除 Dired、*scratch*、终端等非文件缓冲区；当前缓冲区属于某个项目时，
只保留同项目内的文件，避免别的项目文件混进来。"
  (let* ((buffers (tab-line-tabs-window-buffers))
         (current (window-buffer (selected-window)))
         (default-directory (buffer-local-value 'default-directory current))
         (root (ignore-errors (project-root (project-current nil default-directory)))))
    (seq-filter
     (lambda (buffer)
       (and (buffer-file-name buffer)
            (not (with-current-buffer buffer (derived-mode-p 'dired-mode)))
            (or (null root)
                (ignore-errors
                  (file-in-directory-p
                   (buffer-local-value 'default-directory buffer) root)))))
     buffers)))

(setq tab-line-tabs-function #'my/tab-line-tabs-window-files
      ;; 关标签只把这个缓冲区从当前窗口的标签栏挪走，不杀 buffer，另一窗口不变
      tab-line-close-tab-function 'bury-buffer
      tab-line-tab-name-function #'tab-line-tab-name-buffer
      tab-line-tab-name-truncated-max 20)
(global-tab-line-mode 1)
;; 若之前加载过 centaur-tabs，关闭它，避免两套标签栏同时出现。
(when (fboundp 'centaur-tabs-mode)
  (centaur-tabs-mode -1))

;; ===========================================================================
;; 图标
;; ===========================================================================
(use-package all-the-icons
  :ensure t
  :if (display-graphic-p))

;; ===========================================================================
;; 主题
;; ===========================================================================
;; 自定义主题：根据 Ghostty Mellow 色板制作，图形版与 emacs -nw 共用配色。
;; 主题定义见 my-mellow-theme.el；缺失时回退到 ef-cyprus。
(let ((theme-dir (file-name-directory (or load-file-name buffer-file-name))))
  (add-to-list 'custom-theme-load-path theme-dir)
  (require 'my-mellow-theme nil t))
(condition-case err
    (progn
      (mapc #'disable-theme custom-enabled-themes)
      (load-theme 'my-mellow :no-confirm))
  (error
   (message "my-mellow 主题加载失败（%s），回退 ef-cyprus"
            (error-message-string err))
   (require 'ef-themes nil t)
   (load-theme 'ef-cyprus :no-confirm)))

(provide 'init-ui)
;;; init-ui.el ends here
