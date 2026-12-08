;;; init-deepseek.el --- 选中代码咨询 DeepSeek（C-c d c） -*- lexical-binding: t -*-

;;; Commentary:

;; 和 init-codex.el 的 C-c a c 同款体验，但走 DeepSeek Harness 自带的
;; 无头模式（dsh headless），复用本机已登录的 DeepSeek 账号与套餐，
;; 不需要额外配置 API Key。
;;
;; 用法
;;   C-c d c        选中代码后咨询 DeepSeek
;;   C-u C-c d c    不选代码，直接咨询整个缓冲区
;;   C-c C-c        在 *DeepSeek 咨询* 缓冲区里继续追问
;;
;; 安全设计
;;   - 以 read-only 权限运行，DeepSeek 只能读代码，不能改文件；
;;   - approval-policy 设为 never，不会弹出审批；
;;   - 源码与问题通过 stdin 传入，避免命令行长度限制与转义问题。
;;
;; 自定义
;;   my/deepseek-dsh-path    dsh 可执行文件位置（默认取 DeepSeek Harness.app）
;;   my/deepseek-arguments   传给 headless 的参数（权限、模型等都在这里改）
;;   my/deepseek-command     完全自定义命令（列表，最后用 stdin 传问题）

;;; Code:

(require 'subr-x)
(require 'seq)

(defgroup my/deepseek nil
  "用 DeepSeek 咨询选中的代码。"
  :group 'tools)

(defcustom my/deepseek-dsh-path
  "/Applications/DeepSeek Harness.app/Contents/Resources/runtime/cli/bin/dsh"
  "dsh 可执行文件路径；PATH 中能找到 dsh 时优先用 PATH。"
  :type 'file
  :group 'my/deepseek)

(defcustom my/deepseek-arguments
  '("headless" "--permission-mode" "read-only" "--approval-policy" "never" "-")
  "传给 dsh 的参数。`-' 表示从 stdin 读取任务文本。"
  :type '(repeat string)
  :group 'my/deepseek)

(defcustom my/deepseek-command nil
  "完全自定义的调用命令（列表）。
nil 表示使用 `my/deepseek-dsh-path' + `my/deepseek-arguments'。
自定义命令必须从 stdin 读取问题，并在 stdout 输出回答。"
  :type '(repeat string)
  :group 'my/deepseek)

(defcustom my/deepseek-timeout 300
  "单次咨询的最长等待秒数，超时会终止进程。"
  :type 'integer
  :group 'my/deepseek)

(defcustom my/deepseek-max-context-chars 20000
  "随问题发送的代码最多保留多少个字符，超出会截断。"
  :type 'integer
  :group 'my/deepseek)

;; ===========================================================================
;; 会话状态
;; ===========================================================================
(defvar-local my/deepseek--process nil)
(defvar-local my/deepseek--busy nil)
(defvar-local my/deepseek--input-start nil)
(defvar-local my/deepseek--answer-start nil)
(defvar-local my/deepseek--received 0)
(defvar-local my/deepseek--history nil)
(defvar-local my/deepseek--last-question nil)
(defvar-local my/deepseek--timeout-timer nil)

(defvar my/deepseek-chat-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map text-mode-map)
    (keymap-set map "C-c C-c" #'my/deepseek-chat-send)
    map))

(define-derived-mode my/deepseek-chat-mode text-mode "DeepSeek对话"
  "与 DeepSeek 的代码咨询会话；输入问题后按 C-c C-c 发送。")

;; ===========================================================================
;; 命令与清理
;; ===========================================================================
(defun my/deepseek--command ()
  "返回要执行的命令列表；找不到 dsh 时返回 nil。"
  (or my/deepseek-command
      (let ((dsh (or (executable-find "dsh")
                     (and (file-executable-p my/deepseek-dsh-path)
                          my/deepseek-dsh-path))))
        (when dsh
          (append (list dsh) my/deepseek-arguments)))))

(defun my/deepseek--process-environment ()
  "生成子进程环境：去掉会干扰 headless 模式或触发代理告警的变量。"
  (seq-remove (lambda (entry)
                (string-match-p "\\`\\(?:all_proxy\\|ALL_PROXY\\|DSH_PROFILE\\|DSH_SESSION_ID\\)="
                                entry))
              process-environment))

(defun my/deepseek--strip-ansi (text)
  "去掉 TEXT 里的 ANSI 控制序列。"
  (replace-regexp-in-string "\033\\[[0-?]*[ -/]*[@-~]" "" text))

;; ===========================================================================
;; 组装问题
;; ===========================================================================
(defun my/deepseek--context (begin end)
  "把 BEGIN..END 的代码整理成上下文段落。"
  (let* ((source (or (and buffer-file-name (file-name-nondirectory buffer-file-name))
                     (buffer-name)))
         (mode-name (format-mode-line mode-name))
         (content (buffer-substring-no-properties begin end))
         (truncated (> (length content) my/deepseek-max-context-chars)))
    (when truncated
      (setq content (substring content 0 my/deepseek-max-context-chars)))
    (format "文件：%s\n模式：%s\n\n选中代码：\n```\n%s\n```%s"
            source mode-name content
            (if truncated "\n（代码过长，已截断）" ""))))

(defun my/deepseek--prompt (question context)
  "组装发送给 DeepSeek 的完整问题。"
  (string-join
   (delq nil
         (list (when my/deepseek--history
                 (concat "【本缓冲区之前的对话，供参考】\n"
                         (mapconcat #'identity my/deepseek--history "\n\n")))
               (if context
                   (format "请阅读下面的选中代码并回答问题。只给出分析、建议和示例，不要修改任何文件。\n\n%s\n\n问题：%s"
                           context question)
                 (format "请回答下面的问题。只给出分析、建议和示例，不要修改任何文件。\n\n问题：%s"
                         question))))
   "\n\n"))

;; ===========================================================================
;; 进程：流式输出与结束处理
;; ===========================================================================
(defun my/deepseek--filter (process chunk)
  "把子进程 CHUNK 追加到会话缓冲区。"
  (let ((buffer (process-get process 'chat-buffer)))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (let ((inhibit-read-only t)
              (text (my/deepseek--strip-ansi chunk)))
          (setq my/deepseek--received (+ my/deepseek--received (length text)))
          (goto-char (point-max))
          (insert text))))))

(defun my/deepseek--sentinel (process _event)
  "PROCESS 退出后收尾：记录历史、恢复输入区、显示错误。"
  (when (memq (process-status process) '(exit signal))
    (let ((buffer (process-get process 'chat-buffer)))
      (when (buffer-live-p buffer)
        (with-current-buffer buffer
          (when (timerp my/deepseek--timeout-timer)
            (cancel-timer my/deepseek--timeout-timer)
            (setq my/deepseek--timeout-timer nil))
          (setq my/deepseek--busy nil
                my/deepseek--process nil)
          (setq-local header-line-format nil)
          (let* ((inhibit-read-only t)
                 (stderr-buffer (process-get process 'stderr-buffer))
                 (stderr (if (buffer-live-p stderr-buffer)
                             (with-current-buffer stderr-buffer
                               (string-trim (buffer-string)))
                           ""))
                 (answer (string-trim
                          (buffer-substring-no-properties my/deepseek--answer-start (point-max)))))
            (cond
             ((and (zerop my/deepseek--received) (not (string-empty-p stderr)))
              (insert "\n[DeepSeek 没有返回内容]\n" stderr "\n"))
             ((and (zerop my/deepseek--received) (string-empty-p stderr))
              (insert "\n[DeepSeek 没有返回任何内容，请检查 dsh 是否正常登录]\n"))
             ((not (zerop (process-exit-status process)))
              (insert (format "\n[进程异常退出：%s]\n" (process-exit-status process)))))
            ;; 只有真正拿到回答才写入历史
            (when (and (> my/deepseek--received 0)
                       (not (string-empty-p answer)))
              (push (format "用户：%s\n助手：%s" my/deepseek--last-question answer)
                    my/deepseek--history)
              (setq my/deepseek--history (seq-take my/deepseek--history 6)))
            (when (buffer-live-p stderr-buffer)
              (kill-buffer stderr-buffer)))
          (goto-char (point-max))
          (insert "\n\n你（输入后按 C-c C-c）：\n")
          (setq my/deepseek--input-start (copy-marker (point-max))))
        (message "DeepSeek 回答完成")))))

(defun my/deepseek--timeout (process)
  "超时后终止 PROCESS 并提示。"
  (when (process-live-p process)
    (delete-process process)
    (message "DeepSeek 超过 %s 秒没有完成，已终止" my/deepseek-timeout)))

(defun my/deepseek--send (prompt)
  "把 PROMPT 通过 stdin 交给 dsh，并把输出流式写入当前缓冲区。"
  (let ((command (my/deepseek--command)))
    (unless command
      (user-error "未找到 dsh；请确认已安装 DeepSeek Harness，或设置 `my/deepseek-dsh-path'"))
    (setq my/deepseek--busy t
          my/deepseek--received 0
          my/deepseek--answer-start (copy-marker (point-max)))
    (setq-local header-line-format "DeepSeek 正在处理…")
    (let* ((stderr-buffer (generate-new-buffer " *deepseek stderr*"))
           (process
            (let ((process-environment (my/deepseek--process-environment)))
              (make-process
               :name "deepseek-chat"
               :buffer nil
               :command command
               :connection-type 'pipe
               :coding 'utf-8-unix
               :noquery t
               :filter #'my/deepseek--filter
               :sentinel #'my/deepseek--sentinel
               :stderr stderr-buffer))))
      (setq my/deepseek--process process)
      (process-put process 'chat-buffer (current-buffer))
      (process-put process 'stderr-buffer stderr-buffer)
      (setq my/deepseek--timeout-timer
            (run-with-timer my/deepseek-timeout nil #'my/deepseek--timeout process))
      (process-send-string process (concat prompt "\n"))
      (process-send-eof process)
      (message "DeepSeek 正在处理…"))))

;; ===========================================================================
;; 入口
;; ===========================================================================
;;;###autoload
(defun my/deepseek-ask-region (question)
  "把选中的代码和 QUESTION 发送给 DeepSeek。
未选中代码时可用 C-u 前缀咨询整个缓冲区。"
  (interactive
   (progn
     (unless (or (use-region-p) current-prefix-arg)
       (user-error "请先选中要咨询的代码，或用 C-u C-c d c 咨询整个缓冲区"))
     (list (read-string "咨询 DeepSeek: "))))
  (when (string-empty-p (string-trim question))
    (user-error "请输入问题"))
  (let* ((context (if (use-region-p)
                      (my/deepseek--context (region-beginning) (region-end))
                    (my/deepseek--context (point-min) (point-max))))
         (source (or (and buffer-file-name (file-name-nondirectory buffer-file-name))
                     (buffer-name)))
         (buffer (generate-new-buffer "*DeepSeek 咨询*")))
    (with-current-buffer buffer
      (my/deepseek-chat-mode)
      (insert (format "咨询：%s\n文件：%s\n\nDeepSeek：\n" question source))
      (setq my/deepseek--history nil
            my/deepseek--last-question question)
      (add-hook 'kill-buffer-hook
                (lambda ()
                  (when (process-live-p my/deepseek--process)
                    (delete-process my/deepseek--process)))
                nil t)
      (my/deepseek--send (my/deepseek--prompt question context)))
    (pop-to-buffer buffer)))

;;;###autoload
(defun my/deepseek-chat-send ()
  "发送当前会话缓冲区底部输入的问题。"
  (interactive)
  (unless my/deepseek--input-start
    (user-error "当前会话还没有可用的输入区"))
  (when my/deepseek--busy
    (user-error "请等待当前回答完成"))
  (let ((question (string-trim
                   (buffer-substring-no-properties my/deepseek--input-start (point-max)))))
    (when (string-empty-p question)
      (user-error "请输入问题"))
    (let ((inhibit-read-only t))
      (goto-char (point-max))
      (insert "\n\nDeepSeek：\n"))
    (setq my/deepseek--last-question question)
    (my/deepseek--send (my/deepseek--prompt question nil))))

(global-set-key (kbd "C-c d c") #'my/deepseek-ask-region)

(provide 'init-deepseek)
;;; init-deepseek.el ends here
