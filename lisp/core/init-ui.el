;;; init-ui.el --- 字体、主题、模式行与标签栏 -*- lexical-binding: t -*-

;;; Commentary:

;; 外观相关的设置集中在这里，方便整体换主题。
;; 依赖：init-dired 已定义 `my/dired-preview-buffer'（标签栏会读取它）。

;;; Code:

;; 由 init-dired 定义；这里提前声明，便于字节编译与加载顺序调整。
(defvar my/dired-preview-buffer)
(require 'seq)

;; ===========================================================================
;; 字体与初始窗口
;; ===========================================================================
(when (display-graphic-p)
  (let ((font (seq-find (lambda (name) (member name (font-family-list)))
                        '("Iosevka" "Hack Nerd Font"))))
    (when font (set-frame-font (concat font "-14") nil t))))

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
;; 活跃分屏使用低饱和细边框；单窗口保持简洁。
(use-package selected-window-accent-mode
  :ensure t
  :custom
  (selected-window-accent-custom-color "#748496")
  (selected-window-accent-mode-style 'subtle)
  (selected-window-accent-fringe-thickness 2)
  (selected-window-accent-smart-borders t)
  (selected-window-accent-tiling-outline nil)
  :config
  (when (display-graphic-p) (selected-window-accent-mode 1)))

;; ===========================================================================
;; 文件标签：每个窗口独立，使用内置 tab-line。
;; ===========================================================================
(require 'tab-line)
(when (bound-and-true-p centaur-tabs-mode) (centaur-tabs-mode -1))
(setq tab-line-tabs-function #'tab-line-tabs-fixed-window-buffers
      tab-line-tabs-window-buffers-filter-function
      (lambda (buffers)
        (let* ((window (selected-window))
               (current (window-buffer window))
               (temporary (seq-filter #'buffer-live-p
                                      (window-parameter window 'my-cycle-temporary-buffers))))
          (set-window-parameter window 'my-cycle-temporary-buffers temporary)
          (if (memq current temporary)
              (if (buffer-file-name current) (list current) nil)
            (seq-filter (lambda (buffer)
                          (and (buffer-file-name buffer)
                               (not (memq buffer temporary))))
                        buffers))))
      tab-line-close-tab-function 'bury-buffer
      tab-line-new-button-show nil
      tab-line-close-button-show t
      tab-line-switch-cycling t
      tab-line-separator " ")

(defun my/format-file-tab (tab tabs)
  "Render TAB with rounded ends while retaining its original click actions."
  (let* ((selected (if (bufferp tab) (eq tab (window-buffer))
                     (cdr (assq 'selected tab))))
         (face (if selected
                   (if (mode-line-window-selected-p) 'tab-line-tab-current 'tab-line-tab)
                 'tab-line-tab-inactive))
         (background (face-background face nil t))
         (base (face-background 'tab-line nil t))
         (rounded (and (display-graphic-p)
                       (char-displayable-p #xe0b6) (char-displayable-p #xe0b4)))
         (cap-face (list :foreground background :background base))
         (name (tab-line-tab-name-format-default tab tabs))
         (pad (propertize " " 'face face 'tab tab 'keymap tab-line-tab-map
                          'mouse-face 'tab-line-highlight)))
    (concat (propertize (if rounded "" "(") 'face cap-face
                        'tab tab 'keymap tab-line-tab-map 'mouse-face 'tab-line-highlight)
            pad name pad
            (propertize (if rounded "" ")") 'face cap-face
                        'tab tab 'keymap tab-line-tab-map 'mouse-face 'tab-line-highlight))))
(setq tab-line-tab-name-format-function #'my/format-file-tab)

(defun my/enable-file-tab-line ()
  "仅在访问文件的缓冲区启用标签栏。"
  (when buffer-file-name (tab-line-mode 1)))
(add-hook 'find-file-hook #'my/enable-file-tab-line)
(dolist (buffer (buffer-list))
  (with-current-buffer buffer (my/enable-file-tab-line)))

(defun my/style-file-tab-line (&rest _)
  "让标签栏颜色跟随当前主题。"
  (let ((background (face-background 'default nil t))
        (foreground (face-foreground 'default nil t))
        (muted "#aaa8b7")
        (active "#41445c"))
    (set-face-attribute 'tab-line nil :background background :foreground foreground :box nil)
    (set-face-attribute 'tab-line-tab nil :background "#30323f" :foreground foreground :box nil)
    (set-face-attribute 'tab-line-tab-inactive nil :background "#252630" :foreground muted :box nil)
    (set-face-attribute 'tab-line-tab-current nil :background active :foreground "#f1eff7" :weight 'bold :box nil)
    (tab-line-force-update t)))
(add-hook 'enable-theme-functions #'my/style-file-tab-line)
(my/style-file-tab-line)

(global-set-key (kbd "C-<tab>") #'my/cycle-buffer-next)
(global-set-key (kbd "C-S-<tab>") #'my/cycle-buffer-previous)
(global-set-key (kbd "C-c t n") #'tab-line-switch-to-next-tab)
(global-set-key (kbd "C-c t p") #'tab-line-switch-to-prev-tab)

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
