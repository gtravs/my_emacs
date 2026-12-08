;;; init-editing.el --- 编辑行为、窗口与通用快捷键 -*- lexical-binding: t -*-

;;; Commentary:

;; 这里放“所有模式通用”的编辑习惯：
;;   - 缩进 / 括号 / 选中替换等基础开关
;;   - 窗口缩放与切换、关闭缓冲区的快捷键
;;   - CUA 选择模式与系统剪贴板
;;   - 一些与具体语言无关的全局按键
;;
;; 语言相关的缩进放到 lisp/lang/，工具相关的按键放到 lisp/tools/。

;;; Code:

;; ===========================================================================
;; 基础开关
;; ===========================================================================
(require 'cua-base)
(require 'cua-rect)
(require 'scroll-bar)

(repeat-mode 1)                     ; 连续按 C-c ^ ^ ^ 时不必反复按修饰键
(setq confirm-kill-emacs #'yes-or-no-p) ; 退出前确认，防误触
(electric-pair-mode 1)              ; 自动配对括号
(delete-selection-mode 1)           ; 选中文本后输入即替换
(column-number-mode 1)              ; 模式行显示列号
(global-auto-revert-mode 1)         ; 文件被外部修改时自动刷新
(global-so-long-mode 1)             ; 超长行（压缩后的 JS、日志）自动降级，避免卡死
(setq inhibit-startup-message t
      inhibit-startup-screen t)

;; 编程模式下辅助阅读
(add-hook 'prog-mode-hook #'show-paren-mode) ; 高亮匹配括号
(add-hook 'prog-mode-hook #'hs-minor-mode)   ; 代码折叠

;; 界面元素：菜单栏 / 工具栏关闭，图形界面下也关闭滚动条。
(menu-bar-mode -1)
(tool-bar-mode -1)
(when (display-graphic-p)
  (toggle-scroll-bar -1))

;; ===========================================================================
;; 窗口：C-c < > ^ v 连续缩放
;; ===========================================================================
(defvar my-window-repeat-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "<") 'shrink-window-horizontally)
    (define-key map (kbd ">") 'enlarge-window-horizontally)
    (define-key map (kbd "^") 'enlarge-window)
    (define-key map (kbd "v") 'shrink-window)
    map)
  "窗口缩放时的临时按键映射。")

(defun my-shrink-window-horizontally-repeat ()
  "缩小当前窗口宽度，并在 repeat-mode 下保持可重复。"
  (interactive)
  (shrink-window-horizontally 1)
  (set-transient-map my-window-repeat-map t))

(defun my-enlarge-window-horizontally-repeat ()
  "增大当前窗口宽度，并在 repeat-mode 下保持可重复。"
  (interactive)
  (enlarge-window-horizontally 1)
  (set-transient-map my-window-repeat-map t))

(defun my-enlarge-window-repeat ()
  "增大当前窗口高度，并在 repeat-mode 下保持可重复。"
  (interactive)
  (enlarge-window 1)
  (set-transient-map my-window-repeat-map t))

(defun my-shrink-window-repeat ()
  "缩小当前窗口高度，并在 repeat-mode 下保持可重复。"
  (interactive)
  (shrink-window 1)
  (set-transient-map my-window-repeat-map t))

(global-set-key (kbd "C-c <") #'my-shrink-window-horizontally-repeat)
(global-set-key (kbd "C-c >") #'my-enlarge-window-horizontally-repeat)
(global-set-key (kbd "C-c ^") #'my-enlarge-window-repeat)
(global-set-key (kbd "C-c v") #'my-shrink-window-repeat)

;; 方向键切窗口
(use-package windmove
  :ensure nil
  :bind (("C-<left>"  . windmove-left)
         ("C-<right>" . windmove-right)
         ("M-<up>"    . windmove-up)
         ("M-<down>"  . windmove-down)))

;; ===========================================================================
;; 关闭缓冲区：C-q / C-c q
;; ===========================================================================
(defun my-ultimate-kill-buffer-and-window ()
  "安全关闭当前缓冲区；成功后关闭当前窗口。"
  (interactive)
  (let ((buffer (current-buffer))
        (window (selected-window)))
    ;; `kill-buffer' 自行询问未保存内容和关联进程；取消时保留窗口。
    (when (kill-buffer buffer)
      (when (and (window-live-p window) (not (one-window-p t)))
        (delete-window window)))))

;; 保留原有习惯，也提供不覆盖标准 C-q 的按键。
(global-set-key (kbd "C-q") #'my-ultimate-kill-buffer-and-window)
(global-set-key (kbd "C-c q") #'my-ultimate-kill-buffer-and-window)

;; ===========================================================================
;; CUA：矩形编辑与系统剪贴板
;; ===========================================================================
(cua-selection-mode 1)  ; CUA 选择模式（含矩形编辑）

(defun my-cua-smart-paste ()
  "CUA 矩形模式下按矩形粘贴，其余情况普通粘贴。"
  (interactive)
  (if (and cua-mode (cua-rectangle-mark-mode))
      (let ((text (if (fboundp 'ns-get-pasteboard)
                      (ns-get-pasteboard)
                    (current-kill 0))))
        (string-insert-rectangle (region-beginning) (region-end) text)
        (cua--deactivate-rectangle))
    (cua-paste)))

(define-key cua-global-keymap (kbd "s-v") #'my-cua-smart-paste)

(setq select-enable-clipboard t)

;; 终端模式下 M-w 同时写入系统剪贴板（GUI 模式 Emacs 已自动同步）。
(defun my/kill-ring-save (orig-fun beg end &optional region)
  "终端环境下把选区同步到 pbcopy，再执行原始的 `kill-ring-save'。"
  (unless (display-graphic-p)
    (let ((inhibit-message t))
      (shell-command-on-region beg end "pbcopy")))
  (funcall orig-fun beg end region))

(advice-add 'kill-ring-save :around #'my/kill-ring-save)

;; ===========================================================================
;; 常用全局按键
;; ===========================================================================
(global-set-key (kbd "C-<tab>") #'ivy-switch-buffer) ; 快速切换缓冲区（ivy 稍后加载）
(global-set-key (kbd "C-c c")   #'compile)           ; 编译
(global-set-key (kbd "C-;")     #'mark-word)         ; 选中一个词
(global-unset-key (kbd "M-S-@"))
(global-set-key (kbd "C-=") #'text-scale-increase)
(global-set-key (kbd "C--") #'text-scale-decrease)
(put 'scroll-left 'disabled nil)

;; ===========================================================================
;; which-key：内置，改为手动触发，避免打断输入
;; ===========================================================================
(use-package which-key
  :ensure nil
  :config
  (which-key-mode -1)
  :bind (("C-c h k" . which-key-show-top-level)
         ("C-c h p" . which-key-show-major-mode)
         ("C-c h w" . which-key-show-full-hierarchy)))

;; ===========================================================================
;; 跳转结果显示
;; ===========================================================================
(use-package xref
  :ensure nil
  :config
  (setq xref-show-definitions-function #'xref-show-definitions-completing-read))

(provide 'init-editing)
;;; init-editing.el ends here
