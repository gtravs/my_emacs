;;; init-shell.el --- Eshell、终端与异步命令 -*- lexical-binding: t -*-

;;; Commentary:

;; 统一的“在 Emacs 里跑 shell”的入口：
;;   C-`      切换底部 Eshell
;;   C-c e    在右侧新窗口打开 Eshell
;;   C-c h t  打开 / 返回内置交互式终端（ansi-term）
;;   M-!      异步执行 shell 命令，输出到独立缓冲区
;;   C-c SPC  工作入口：文件 / 目录 / 项目 / 最近文件 / 缓冲区 / 命令 / 终端

;;; Code:

;; ===========================================================================
;; Eshell
;; ===========================================================================
(defvar my-eshell-toggle-buffer nil "记录当前的 eshell buffer。")
(defvar my-eshell-previous-window-config nil "记录切换前窗口配置。")

(defun my-eshell-toggle ()
  "切换显示或隐藏 eshell 缓冲区，并确保光标定位到 Eshell。"
  (interactive)
  (let ((buf (or my-eshell-toggle-buffer (get-buffer "*eshell*"))))
    (if (and buf (get-buffer-window buf 'visible))
        ;; 如果 eshell 缓冲区在当前某个窗口可见，则隐藏它
        (progn
          (quit-window nil (get-buffer-window buf))
          (message "Eshell hidden."))
      ;; 如果 eshell 缓冲区不可见（或不存在），则显示它
      (unless (and buf (buffer-live-p buf))
        (setq buf (generate-new-buffer "*eshell*"))
        (with-current-buffer buf
          (eshell-mode))
        (setq my-eshell-toggle-buffer buf))

      ;; 显示缓冲区并确保光标定位到 Eshell
      (let ((eshell-window (display-buffer-below-selected buf nil)))
        (select-window eshell-window)
        (when (eq (window-buffer eshell-window) buf)
          (with-current-buffer buf
            (goto-char (point-max)))))
      (message "Eshell shown."))))

(defun my/term-close ()
  "关闭当前终端缓冲区（含其进程），并收起当前窗口。"
  (interactive)
  (let ((buffer (current-buffer))
        (window (selected-window)))
    (when-let* ((process (get-buffer-process buffer)))
      (set-process-query-on-exit-flag process nil))
    (when (kill-buffer buffer)
      (when (and (window-live-p window) (not (one-window-p t)))
        (delete-window window)))))

;; 终端 char/line 模式下 C-q 不再发送裸 C-q，而是直接关闭终端。
(with-eval-after-load 'term
  (define-key term-raw-map (kbd "C-q") #'my/term-close)
  (define-key term-mode-map (kbd "C-q") #'my/term-close)
  (define-key term-raw-map (kbd "C-S-q") #'my/kill-buffer-hard)
  (define-key term-mode-map (kbd "C-S-q") #'my/kill-buffer-hard)
  (define-key term-raw-map (kbd "C-c q") #'my/term-close)
  (define-key term-mode-map (kbd "C-c q") #'my/term-close))

(global-set-key (kbd "C-`") #'my-eshell-toggle)

(defun my/eshell-always-right ()
  "总是在右侧新窗口打开 eshell。"
  (interactive)
  (split-window-right)
  (other-window 1)
  (eshell))

(global-set-key (kbd "C-c e") #'my/eshell-always-right)

;; ===========================================================================
;; ansi-term：一个可复用的交互式终端
;; ===========================================================================
(defun my/terminal ()
  "打开或返回内置的交互式终端；已有进程继续运行。"
  (interactive)
  (let ((buffer (get-buffer "*Home Terminal*")))
    (if (and (buffer-live-p buffer) (get-buffer-process buffer)
             (process-live-p (get-buffer-process buffer)))
        (switch-to-buffer buffer)
      (let ((shell (or (getenv "SHELL") shell-file-name "/bin/sh"))
            (default-directory (if (or (file-remote-p default-directory)
                                       (not (file-directory-p default-directory)))
                                   (expand-file-name "~/")
                                 default-directory)))
        (unless (file-executable-p shell)
          (user-error "找不到可执行的 Shell：%s" shell))
        (when (buffer-live-p buffer)
          (with-current-buffer buffer
            (rename-buffer "*Home Terminal (finished)*" t)))
        (ansi-term shell "Home Terminal")))))

;; ===========================================================================
;; 异步 shell 命令：M-!
;; ===========================================================================
(defun my/shell-command-async-output (command)
  "异步执行 COMMAND，把输出写入独立缓冲区并上下分屏显示。"
  (interactive
   (list
    (read-shell-command "Shell command: ")))
  (let* ((buffer-name (format "*Shell Command: %s*" command))
         (output-buffer (get-buffer-create buffer-name)))
    (with-current-buffer output-buffer
      (setq buffer-read-only nil)
      (erase-buffer))
    ;; 异步启动，避免长命令卡住 Emacs。
    (start-process-shell-command buffer-name output-buffer command)
    (let ((split-width-threshold nil)   ; 禁止自动左右分屏
          (split-height-threshold 0))   ; 只要有高度就允许上下分屏
      (pop-to-buffer output-buffer))
    (message "Started async process: %s" command)
    (select-window (get-buffer-window output-buffer))))

(global-set-key (kbd "M-!") #'my/shell-command-async-output)

;; ===========================================================================
;; 统一工作入口
;; ===========================================================================
;; shell-mode / eshell 的 ANSI 颜色由 ansi-color-for-comint-mode 默认处理。
(require 'recentf)

(defun my/recent-files ()
  "选择最近打开的文件。"
  (interactive)
  (unless recentf-mode (recentf-mode 1))
  (if recentf-list
      (call-interactively #'consult-recent-file)
    (message "暂无最近文件")))

(defun my/workflow ()
  "通过统一入口打开文件、项目、命令或交互式终端。"
  (interactive)
  (let* ((actions '(("文件"     . find-file)
                    ("目录"     . my/dired-open-directory)
                    ("项目"     . project-switch-project)
                    ("最近文件" . my/recent-files)
                    ("缓冲区"   . consult-buffer)
                    ("命令"     . execute-extended-command)
                    ("终端"     . my/terminal)))
         (choice (completing-read "工作入口: " actions nil t)))
    (call-interactively (cdr (assoc choice actions)))))

(global-set-key (kbd "C-c h t") #'my/terminal)
(global-set-key (kbd "C-c h r") #'my/recent-files)
(global-set-key (kbd "C-c SPC") #'my/workflow)

(provide 'init-shell)
;;; init-shell.el ends here
