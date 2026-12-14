;;; init-shell.el --- Eshell、终端与异步命令 -*- lexical-binding: t -*-

;;; Commentary:

;; 统一的“在 Emacs 里跑 shell”的入口：
;;   C-`      切换底部 Ghostel
;;   C-c e    在右侧新窗口打开 Ghostel
;;   C-c h t  打开 / 返回Ghostel 交互式终端
;;   M-!      异步执行 shell 命令，输出到独立缓冲区
;;   C-c SPC  工作入口：文件 / 目录 / 项目 / 最近文件 / 缓冲区 / 命令 / 终端

;;; Code:

(require 'cl-lib)

(defvar my-eshell-toggle-buffer nil "底部 Ghostel 终端缓冲区。")

(defun my/ghostel--live-p (buffer)
  "判断 BUFFER 中的 Ghostel 进程是否仍在运行。"
  (and (buffer-live-p buffer)
       (with-current-buffer buffer
         (and (derived-mode-p 'ghostel-mode)
              (boundp 'ghostel--process)
              (process-live-p ghostel--process)))))

(defun my/ghostel--require ()
  "加载 Ghostel，缺失时给出明确提示。"
  (unless (require 'ghostel nil t)
    (user-error "Ghostel 未安装或无法加载，请检查包配置")))

(defun my/ghostel--create (name)
  "在当前目录创建名为 NAME 的新终端。"
  (my/ghostel--require)
  (ghostel-create name))

(defun my-eshell-toggle ()
  "显示或隐藏底部 Ghostel，隐藏时保留进程。"
  (interactive)
  (let* ((buffer my-eshell-toggle-buffer)
         (window (and (buffer-live-p buffer) (get-buffer-window buffer t))))
    (if window
        (quit-window nil window)
      (unless (my/ghostel--live-p buffer)
        (setq buffer (my/ghostel--create "*底部终端*")
              my-eshell-toggle-buffer buffer))
      (select-window (display-buffer buffer '((display-buffer-reuse-window display-buffer-below-selected)
                                               (window-height . 0.3)))))))

(defun my/term-close ()
  "关闭当前终端及其窗口，使用 Ghostel 的进程确认策略。"
  (interactive)
  (let ((buffer (current-buffer)) (window (selected-window)))
    (when (kill-buffer buffer)
      (when (and (window-live-p window) (not (one-window-p t)))
        (delete-window window)))))

(defun my/eshell-always-right ()
  "在右侧分屏打开新的 Ghostel 终端。"
  (interactive)
  (let ((buffer (my/ghostel--create "*终端*")))
    (select-window (display-buffer buffer '((display-buffer-in-side-window)
                                            (side . right) (window-width . 0.5))))))

(defun my/terminal ()
  "打开或返回交互式 Ghostel 终端。"
  (interactive)
  (let ((buffer (get-buffer "*Home Terminal*")))
    (unless (my/ghostel--live-p buffer)
      (setq buffer (my/ghostel--create "*Home Terminal*")))
    (pop-to-buffer buffer)))

(defun my/shell-command-async-output (command)
  "用 Ghostel 异步运行 COMMAND。"
  (interactive (list (read-shell-command "Shell command: ")))
  (my/ghostel--require)
  (require 'ghostel-shell-command)
  (let ((buffer (ghostel-shell-command command)))
    (pop-to-buffer buffer)))

(global-set-key (kbd "C-`") #'my-eshell-toggle)
(global-set-key (kbd "C-c e") #'my/eshell-always-right)
(global-set-key (kbd "M-!") #'my/shell-command-async-output)

;; 交互式调用旧入口时也统一使用 Ghostel；程序内部调用保持原有语义。
(dolist (command '(eshell shell term ansi-term))
  (global-set-key (vector 'remap command) #'my/terminal))

(defun my/ghostel-hide-line-numbers ()
  "终端和编译结果中不显示编辑器行号。"
  (display-line-numbers-mode -1))

(add-hook 'ghostel-mode-hook #'my/ghostel-hide-line-numbers)
(add-hook 'ghostel-compile-view-mode-hook #'my/ghostel-hide-line-numbers)

(defun my/ghostel-select-input ()
  "选中 Ghostel 当前可编辑输入，不选中终端历史输出。"
  (interactive)
  (unless (eq ghostel--input-mode 'line)
    (when (ghostel-alt-screen-p)
      (user-error "全屏终端程序中请先退出程序，再选择命令输入"))
    (ghostel-line-mode))
  (let ((start (and (markerp ghostel--line-input-start)
                    (marker-position ghostel--line-input-start)))
        (end (and (markerp ghostel--line-input-end)
                  (marker-position ghostel--line-input-end))))
    (unless (and start end) (user-error "终端输入尚未就绪，请稍后重试"))
    (goto-char end)
    (push-mark start t t)))

(defun my/ghostel-kill-input-lines (&optional arg)
  "按现有整行删除规则处理当前输入，保留提示符和历史。"
  (interactive "p")
  (unless (eq ghostel--input-mode 'line)
    (user-error "请先按 C-c C-l 切换到终端行编辑模式"))
  (let ((start (and (markerp ghostel--line-input-start)
                    (marker-position ghostel--line-input-start)))
        (end (and (markerp ghostel--line-input-end)
                  (marker-position ghostel--line-input-end))))
    (unless (and start end (<= start (point) end)
                 (or (not (use-region-p))
                     (and (<= start (region-beginning)) (<= (region-end) end))))
      (user-error "请先在当前命令输入中操作"))
    (save-restriction
      (narrow-to-region start end)
      (my/kill-whole-line-or-region arg))))

(with-eval-after-load 'ghostel
  ;; 行模式让输入成为可选中、可删除的 Emacs 文本。
  (setq ghostel-initial-input-mode 'line)
  (put 'ghostel-line-mode-self-insert 'delete-selection t)
  ;; fish 会把 Ghostel 识别为 Ghostty 并自动启动 tmux；只在此关闭自动启动。
  (setq ghostel-environment
        (cons "AUTO_TMUX=off"
              (cl-remove-if (lambda (entry) (string-match-p "\\`AUTO_TMUX\\(?:=\\|\\'\\)" entry))
                            ghostel-environment)))
  ;; 保留用户的窗口、缓冲区、选区快捷键，并保留 C-c C-c 作为终端中断。
  (dolist (map (list ghostel-mode-map ghostel-semi-char-mode-map
                     ghostel-char-mode-map ghostel-readonly-mode-map
                     ghostel-line-mode-map))
    (dolist (binding '(("C-q" . my/term-close)
                       ("C-S-q" . my/kill-buffer-hard)
                       ("C-`" . my-eshell-toggle)
                       ("C-<left>" . windmove-left)
                       ("C-<right>" . windmove-right)
                       ("M-<up>" . windmove-up)
                       ("M-<down>" . windmove-down)
                       ("C-<tab>" . my/cycle-buffer-next)
                       ("C-S-<tab>" . my/cycle-buffer-previous)
                       ("<backtab>" . tab-line-switch-to-prev-tab)
                       ("M-S-a" . my/ghostel-select-input)
                       ("M-A" . my/ghostel-select-input)
                       ("s-a" . my/ghostel-select-input)
                       ("C-;" . mark-word)
                       ("M-S-p" . my/tty-select-previous-line)
                       ("M-S-n" . my/tty-select-next-line)))
      (define-key map (kbd (car binding)) (cdr binding))))
  ;; 这些编辑命令只约束行模式；终端历史和提示符不可删除。
  (define-key ghostel-line-mode-map (kbd "C-x h") #'my/ghostel-select-input)
  (define-key ghostel-line-mode-map (kbd "C-c k") #'my/ghostel-kill-input-lines)
  (define-key ghostel-line-mode-map (kbd "C-S-<backspace>") #'my/ghostel-kill-input-lines)
  (setq ghostel-readonly-fast-exit nil))

;; 使用 Ghostel 自带集成，保留编译错误解析、跳转和重新编译。
(when (require 'ghostel-compile nil t)
  (ghostel-compile-global-mode 1))
(when (require 'ghostel-shell-command nil t)
  (ghostel-shell-command-global-mode 1))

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

(provide 'init-shell)
;;; init-shell.el ends here
