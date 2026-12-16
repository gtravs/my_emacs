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
  "关闭当前终端缓冲区并保留窗口，使用 Ghostel 的进程确认策略。"
  (interactive)
  (kill-buffer (current-buffer)))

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

(defcustom my/ssh-connection-timeout 8
  "Maximum seconds for SSH to establish the network connection."
  :type 'integer :group 'tramp)
(defcustom my/ssh-tramp-connection-timeout 15
  "Maximum seconds for TRAMP to establish an SSH session, excluding password input."
  :type 'integer :group 'tramp)
(defvar my/ssh--tramp-managed-args nil)
(defun my/ssh-configure-tramp-timeouts ()
  "Apply bounded connection waits to TRAMP's ssh method, preserving interactive auth."
  (when-let* ((method (assoc "ssh" tramp-methods))
              (args-entry (assq 'tramp-login-args (cdr method))))
    (let* ((args (cl-remove-if (lambda (arg) (member arg my/ssh--tramp-managed-args))
                               (cadr args-entry)))
           (timeout (max 1 my/ssh-connection-timeout)))
      (setq my/ssh--tramp-managed-args
            `(("-o" ,(format "ConnectTimeout=%d" timeout)) ("-o" "ConnectionAttempts=1")))
      (setcar (cdr args-entry) (append my/ssh--tramp-managed-args args))
      (if-let* ((timeout-entry (assq 'tramp-connection-timeout (cdr method))))
          (setcar (cdr timeout-entry) (max 1 my/ssh-tramp-connection-timeout))
        (setcdr method (cons (list 'tramp-connection-timeout (max 1 my/ssh-tramp-connection-timeout))
                             (cdr method)))))))
(with-eval-after-load 'tramp (my/ssh-configure-tramp-timeouts))

(defvar my/ssh-host-history nil "本次 Emacs 会话输入过的 SSH 主机。")
(defvar my/ssh-saved-hosts nil "本机保存的 SSH 主机别名，不包含认证信息。")
(defvar my/ssh-saved-hosts-loaded nil)
(defvar my/ssh-saved-hosts-file (locate-user-emacs-file "var/ssh-hosts.el"))

(defun my/ssh-valid-host-p (host)
  "判断 HOST 是否为可用的 SSH 别名或用户名及主机。"
  (and (stringp host) (string-match-p "\\`[[:alnum:]_.@-]+\\'" host)))

(defun my/ssh-load-saved-hosts ()
  "从本地数据文件读取常用主机，不执行文件内容。"
  (unless my/ssh-saved-hosts-loaded
    (setq my/ssh-saved-hosts-loaded t)
    (when (file-readable-p my/ssh-saved-hosts-file)
      (condition-case err
          (with-temp-buffer
            (insert-file-contents my/ssh-saved-hosts-file)
            (let ((data (read (current-buffer))))
              (when (listp data)
                (setq my/ssh-saved-hosts (seq-filter #'my/ssh-valid-host-p data)))))
        (error (message "读取 SSH 主机列表失败：%s" (error-message-string err))))))
  my/ssh-saved-hosts)

(defun my/ssh-save-hosts ()
  "安全写入本地 SSH 主机列表。"
  (let ((dir (file-name-directory my/ssh-saved-hosts-file)) temp)
    (make-directory dir t)
    (unwind-protect
        (progn
          (setq temp (make-temp-file (expand-file-name ".ssh-hosts-" dir)))
          (set-file-modes temp #o600)
          (with-temp-file temp (prin1 my/ssh-saved-hosts (current-buffer)) (insert "\n"))
          (rename-file temp my/ssh-saved-hosts-file t)
          (setq temp nil))
      (when (and temp (file-exists-p temp)) (delete-file temp)))))

(defun my/ssh-remember-host (host)
  "保存 HOST 供下次启动 Emacs 后选择。"
  (my/ssh-load-saved-hosts)
  (setq my/ssh-saved-hosts (cons host (delete host my/ssh-saved-hosts)))
  (condition-case err (my/ssh-save-hosts)
    (error (message "SSH 主机未能保存：%s" (error-message-string err)))))

(defun my/ssh-config-hosts ()
  "读取 SSH 配置中的 Host 别名及本机保存的主机。"
  (let ((file (expand-file-name "~/.ssh/config")) hosts)
    (when (file-readable-p file)
      (with-temp-buffer
        (insert-file-contents file)
        (goto-char (point-min))
        (let ((case-fold-search t))
          (while (re-search-forward "^[ \t]*Host[ \t]+\\([^#\n]+\\)" nil t)
            (dolist (host (split-string (match-string-no-properties 1) "[ \t]+" t))
              (when (my/ssh-valid-host-p host) (push host hosts)))))))
    (delete-dups (append (my/ssh-load-saved-hosts) (nreverse hosts)
                         (copy-sequence my/ssh-host-history)))))

(defun my/ssh-read-directory (&optional choose-host)
  "选择 SSH 主机；当前是远程目录时直接使用，除非 CHOOSE-HOST。"
  (if (and (not choose-host) (file-remote-p default-directory))
      default-directory
    (let* ((default-directory (expand-file-name "~/"))
           (host (string-trim (completing-read
                               "SSH 主机或 用户名@地址：" (my/ssh-config-hosts)
                               nil nil nil 'my/ssh-host-history))))
      (when (string-empty-p host) (user-error "未输入 SSH 主机"))
      (unless (my/ssh-valid-host-p host)
        (user-error "请输入 SSH 别名或 用户名@主机；端口请在 ~/.ssh/config 中配置"))
      (my/ssh-remember-host host)
      (format "/ssh:%s:~/" host))))

(defun my/ssh-remote-files (&optional choose-host)
  "选择 SSH 主机，用 Dired 打开远程目录；前缀参数选择其他主机。"
  (interactive "P")
  (dired (my/ssh-read-directory choose-host)))

(defun my/ssh-remote-terminal (&optional choose-host)
  "在远程目录启动 Ghostel；前缀参数选择其他主机。"
  (interactive "P")
  (let* ((default-directory (my/ssh-read-directory choose-host))
         (buffer (my/ghostel--create "*SSH 终端*")))
    (pop-to-buffer buffer)))

(defun my/ssh-forget-host ()
  "从本地列表移除一个主机，不修改 SSH 配置。"
  (interactive)
  (my/ssh-load-saved-hosts)
  (unless my/ssh-saved-hosts (user-error "没有本地保存的主机"))
  (let ((host (completing-read "移除已保存的主机：" my/ssh-saved-hosts nil t)))
    (setq my/ssh-saved-hosts (delete host my/ssh-saved-hosts)
          my/ssh-host-history (delete host my/ssh-host-history))
    (my/ssh-save-hosts)
    (message "已移除 %s；SSH 配置中的别名仍可使用" host)))

(defun my/ssh-close-terminal ()
  "关闭当前远程 Ghostel 及其 SSH 会话，保留其他窗口。"
  (interactive)
  (unless (and (derived-mode-p 'ghostel-mode) (file-remote-p default-directory))
    (user-error "请在通过 TRAMP 打开的远程 Ghostel 中使用；普通 ssh 请输入 exit"))
  (when (kill-buffer (current-buffer)) (message "当前远程终端已关闭")))

(defun my/ssh-cleanup-connection ()
  "选择并清理 TRAMP 连接；远程进程可能被终止。"
  (interactive)
  (require 'tramp)
  (when (yes-or-no-p "清理 TRAMP 连接可能结束关联进程，继续？ ")
    (call-interactively #'tramp-cleanup-connection)))

(defun my/ssh-password-cache-settings ()
  "设置本次 Emacs 会话的密码缓存有效期。"
  (interactive)
  (require 'password-cache)
  (pcase (completing-read "密码缓存（本次 Emacs 会话）："
                          '("使用默认短暂缓存" "记住到退出 Emacs" "禁用密码缓存") nil t)
    ("使用默认短暂缓存" (setq password-cache t password-cache-expiry 16))
    ("记住到退出 Emacs" (setq password-cache t password-cache-expiry nil))
    ("禁用密码缓存" (setq password-cache nil) (password-reset)))
  (message "密码缓存设置已更新，仅对 Emacs 使用的密码缓存生效"))

(defun my/ssh-active-terminals ()
  "列出运行中的 TRAMP Ghostel 远程终端及其缓冲区。"
  (let (sessions)
    (dolist (buffer (buffer-list))
      (when (my/ghostel--live-p buffer)
        (with-current-buffer buffer
          (let* ((method (file-remote-p default-directory 'method))
                 (user (file-remote-p default-directory 'user))
                 (host (file-remote-p default-directory 'host)))
            (when (and method host)
              (push (cons (format "%s：%s%s  ·  %s" (upcase method)
                                  (if user (concat user "@") "") host
                                  (buffer-name buffer))
                          buffer)
                    sessions))))))
    (nreverse sessions)))

(defun my/ssh-switch-active-terminal ()
  "选择并切回运行中的远程 Ghostel 终端。"
  (interactive)
  (let* ((sessions (my/ssh-active-terminals)))
    (unless sessions (user-error "没有运行中的远程 Ghostel 终端"))
    (let* ((name (completing-read "远程终端：" sessions nil t))
           (buffer (cdr (assoc name sessions))))
      (unless (my/ghostel--live-p buffer) (user-error "该远程终端已经关闭"))
      (pop-to-buffer buffer))))

(defun my/ssh-transfer-directory ()
  "选择当前远程目录、活动远程终端或已保存的 SSH 主机。"
  (let* ((current (and (file-remote-p default-directory) default-directory))
         (sessions (my/ssh-active-terminals))
         (choices
          (append
           (when current (list (cons (concat "当前目录：" current) current)))
           (mapcar (lambda (entry)
                     (cons (concat "已连接 · " (car entry))
                           (buffer-local-value 'default-directory (cdr entry))))
                   sessions)
           (mapcar (lambda (host)
                     (cons (concat "SSH：" host) (format "/ssh:%s:~/" host)))
                   (my/ssh-config-hosts))))
         (name (completing-read "选择远程主机："
                                (append (mapcar #'car choices) '("输入新服务器")) nil t)))
    (if (equal name "输入新服务器")
        (my/ssh-read-directory t)
      (or (cdr (assoc name choices)) (user-error "请选择远程主机")))))

(defun my/ssh-copy-file (source target)
  "将 SOURCE 复制到 TARGET；覆盖已有文件前询问。"
  (when (file-directory-p source) (user-error "请选择文件，暂不支持传输目录"))
  (let ((overwrite (file-exists-p target)))
    (when (and overwrite (not (yes-or-no-p (format "文件 %s 已存在，覆盖？ " target))))
      (user-error "已取消传输"))
    (copy-file source target (and overwrite t))
    (message "传输完成：%s" target)))

(defun my/ssh-upload-file ()
  "选择本地文件并上传到指定 SSH 主机目录。"
  (interactive)
  (let* ((remote (my/ssh-transfer-directory))
         (default-directory (expand-file-name "~/"))
         (source (read-file-name "上传本地文件：" default-directory nil t))
         (remote-dir (read-directory-name "上传到远程目录：" remote nil t)))
    (when (file-remote-p source) (user-error "请选择本地文件"))
    (unless (file-remote-p remote-dir) (user-error "请选择远程目录"))
    (my/ssh-copy-file source (expand-file-name (file-name-nondirectory source) remote-dir))))

(defun my/ssh-download-file ()
  "选择 SSH 主机上的文件并下载到本地目录。"
  (interactive)
  (let* ((remote (my/ssh-transfer-directory))
         (source (read-file-name "下载远程文件：" remote nil t))
         (default-directory (expand-file-name "~/"))
         (local-dir (read-directory-name "保存到本地目录：" default-directory nil t)))
    (unless (file-remote-p source) (user-error "请选择远程文件"))
    (when (file-remote-p local-dir) (user-error "请选择本地目录"))
    (my/ssh-copy-file source (expand-file-name (file-name-nondirectory source) local-dir))))

(defun my/ssh-manage ()
  "管理 SSH 主机和连接。"
  (interactive)
  (pcase (completing-read "SSH 管理："
                          '("移除已保存的服务器" "密码缓存设置"
                            "关闭当前远程终端" "清理 TRAMP 连接") nil t)
    ("移除已保存的服务器" (my/ssh-forget-host))
    ("密码缓存设置" (my/ssh-password-cache-settings))
    ("关闭当前远程终端" (my/ssh-close-terminal))
    ("清理 TRAMP 连接" (my/ssh-cleanup-connection))))

(defun my/ssh-hub ()
  "选择已保存的服务器直接连接，或者选择其他 SSH 操作。"
  (interactive)
  (let* ((hosts (my/ssh-config-hosts))
         (entries (mapcar (lambda (host) (cons (concat "SSH：" host) host)) hosts))
         (candidates (append (mapcar #'car entries)
                             '("已连接的终端" "连接新服务器" "浏览远程文件" "上传文件" "下载文件" "管理连接")))
         (collection (lambda (input predicate action)
                       (if (eq action 'metadata)
                           '(metadata (display-sort-function . identity)
                                      (cycle-sort-function . identity))
                         (complete-with-action action candidates input predicate))))
         (choice (completing-read "SSH：" collection nil t))
         (host (cdr (assoc choice entries))))
    (if host
        (let ((default-directory (format "/ssh:%s:~/" host)))
          (my/ssh-remember-host host)
          (my/ssh-remote-terminal))
      (pcase choice
        ("已连接的终端" (my/ssh-switch-active-terminal))
        ("连接新服务器" (my/ssh-remote-terminal t))
        ("浏览远程文件" (my/ssh-remote-files))
        ("上传文件" (my/ssh-upload-file))
        ("下载文件" (my/ssh-download-file))
        ("管理连接" (my/ssh-manage))))))

(global-set-key (kbd "C-c s s") #'my/ssh-hub)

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

(defun my/ghostel-interrupt-foreground ()
  "Interrupt the foreground terminal program while preserving the session."
  (interactive)
  (unless (and (derived-mode-p 'ghostel-mode) (my/ghostel--live-p (current-buffer)))
    (user-error "当前终端没有运行中的会话"))
  (if (and (eq ghostel--input-mode 'line) (fboundp 'ghostel-line-mode-interrupt))
      (ghostel-line-mode-interrupt)
    (ghostel-send-C-c)))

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
    (dolist (binding '(("s-." . my/ghostel-interrupt-foreground)
                       ("C-q" . my/term-close)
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
