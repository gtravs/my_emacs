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
;; 分屏：新窗口优先显示另一个文件，避免两个窗口重复同一个文件
;; ===========================================================================
(defun my/other-file-buffer ()
  "返回最近使用的另一个文件缓冲区；没有则返回 nil。"
  (seq-find (lambda (buffer)
              (and (not (eq buffer (current-buffer)))
                   (buffer-file-name buffer)
                   (not (with-current-buffer buffer
                          (or (derived-mode-p 'dired-mode)
                              (bound-and-true-p my/dired-preview-buffer))))
                   (not (string-prefix-p " " (buffer-name buffer)))))
            (buffer-list)))

(defun my/split-window-right-other-file (&optional arg)
  "向右分屏；新窗口优先切到另一个文件（前缀参数则保持同一文件）。"
  (interactive "P")
  (let ((new (split-window-right (and arg (prefix-numeric-value arg))))
        (other (and (not arg) (my/other-file-buffer))))
    (when other
      (with-selected-window new (switch-to-buffer other)))
    new))

(defun my/split-window-below-other-file (&optional arg)
  "向下分屏；新窗口优先切到另一个文件（前缀参数则保持同一文件）。"
  (interactive "P")
  (let ((new (split-window-below (and arg (prefix-numeric-value arg))))
        (other (and (not arg) (my/other-file-buffer))))
    (when other
      (with-selected-window new (switch-to-buffer other)))
    new))

(global-set-key (kbd "C-x 3") #'my/split-window-right-other-file)
(global-set-key (kbd "C-x 2") #'my/split-window-below-other-file)

;; ===========================================================================
;; 关闭缓冲区：C-q / C-c q
;; ===========================================================================
(defun my-ultimate-kill-buffer-and-window ()
  "关闭当前文件并保留窗口；同一文件在别的分屏还显示时只关当前分屏。"
  (interactive)
  (let* ((buffer (current-buffer))
         (file-buffer-p (buffer-file-name))
         (window (selected-window))
         (views (length (get-buffer-window-list buffer nil t))))
    (cond
     ;; 同一缓冲区还在其他窗口显示：只收起当前分屏，文件继续留在另一边。
     ((and (> views 1) (not (one-window-p t)))
      (delete-window window))
     (t
      ;; `kill-buffer' 自行询问未保存内容和关联进程；取消时保留窗口。
      (when (kill-buffer buffer)
        (if file-buffer-p
            (when (fboundp 'my/bear-after-file-close)
              (my/bear-after-file-close window))
          (when (and (window-live-p window) (not (one-window-p t)))
            (delete-window window))))))))

;; 保留原有习惯，也提供不覆盖标准 C-q 的按键。
(defun my/kill-buffer-hard ()
  "强制关闭当前缓冲区（即使它还在其他窗口显示），并收起当前窗口。"
  (interactive)
  (let ((buffer (current-buffer))
        (window (selected-window)))
    (when (kill-buffer buffer)
      (when (and (window-live-p window) (not (one-window-p t)))
        (delete-window window)))))

;; C-q：温和关闭（同一文件还有其他分屏时只收当前分屏）
;; C-c q：强制 kill 缓冲区；标准 C-x k 仍然可用
(global-set-key (kbd "C-q") #'my-ultimate-kill-buffer-and-window)
(global-set-key (kbd "C-c q") #'my/kill-buffer-hard)

;; Hexl 自带的 C-q 优先于全局绑定；保留原功能到 C-c C-q。
(with-eval-after-load 'hexl
  (define-key hexl-mode-map (kbd "C-q") #'my-ultimate-kill-buffer-and-window)
  (define-key hexl-mode-map (kbd "C-c C-q") #'hexl-quoted-insert))

;; 只重新执行指定模块；重新加载 init.el 的 require 不会刷新已加载模块。
(defun my/reload-config-module (file)
  "重新加载配置模块 FILE；若文件在缓冲区中修改过，先询问是否保存。"
  (interactive
   (list (let* ((root (expand-file-name "lisp/" my/emacs-dir))
                (current buffer-file-name)
                (default (if (and current (file-in-directory-p current root)
                                  (string-suffix-p ".el" current))
                             current
                           (expand-file-name "core/init-editing.el" root))))
           (read-file-name "重载配置模块: " (file-name-directory default)
                           default t (file-name-nondirectory default)))))
  (let ((buffer (find-buffer-visiting file)))
    (when (and buffer (buffer-modified-p buffer))
      (unless (yes-or-no-p (format "保存 %s 后重载？" (buffer-name buffer)))
        (user-error "已取消重载"))
      (with-current-buffer buffer (save-buffer)))
    (load-file file)
    (message "配置模块已重载: %s" (file-name-nondirectory file))))

(global-set-key (kbd "C-c r") #'my/reload-config-module)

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
(global-set-key (kbd "C-<tab>") #'consult-buffer) ; 快速切换缓冲区（Consult 稍后加载）

;; Ghostty/tmux 使用专用终端序列区分 Tab 的修饰键。
;; 只影响明确编码的序列，不改变普通 Tab 或 C-i。
(defun my/setup-terminal-tab-keys ()
  "设置终端中带修饰键的 Tab 输入序列。"
  (define-key input-decode-map "\e[9001~" [C-tab])
  (define-key input-decode-map "\e[9002~" [C-S-tab])
  (define-key input-decode-map "\e[9003~" [C-M-tab]))

(my/setup-terminal-tab-keys)
(add-hook 'tty-setup-hook #'my/setup-terminal-tab-keys)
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
