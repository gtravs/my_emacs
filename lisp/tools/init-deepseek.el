;;; init-deepseek.el --- 选中代码咨询 DeepSeek（C-c d c） -*- lexical-binding: t -*-

;;; Commentary:

;; 与 init-codex.el 的 C-c a c 同款体验：选中代码 → 提问 → 在独立缓冲区里
;; 流式查看回答，并可继续追问。
;;
;; 两种后端（`my/deepseek-backend'）：
;;   api  直连 DeepSeek 官方 API（默认），流式返回，速度最快，不依赖 dsh。
;;   dsh  调用 DeepSeek Harness 的无头模式（dsh headless），回答里可以做
;;        项目级工具调用；但同样需要 DeepSeek API Key。
;;
;; 凭据优先级：my/deepseek-api-key → 环境变量 DEEPSEEK_API_KEY →
;;             ~/.config/deepseek/api-key 文件（可直接用 M-x my/deepseek-set-api-key 写入）。
;;
;; 用法
;;   C-c d c        选中代码后咨询 DeepSeek
;;   C-u C-c d c    不选代码，直接咨询整个缓冲区
;;   C-c C-c        在 *DeepSeek 咨询* 缓冲区里继续追问
;;   M-x my/deepseek-set-api-key   交互式保存 API Key（权限 600）

;;; Code:

(require 'subr-x)
(require 'seq)
(require 'json)

(defgroup my/deepseek nil
  "用 DeepSeek 咨询选中的代码。"
  :group 'tools)

(defcustom my/deepseek-backend 'api
  "使用哪种方式调用 DeepSeek。"
  :type '(choice (const :tag "官方 API（流式，推荐）" api)
                 (const :tag "DeepSeek Harness 无头模式" dsh))
  :group 'my/deepseek)

(defcustom my/deepseek-api-url "https://api.deepseek.com/chat/completions"
  "OpenAI 兼容的 chat/completions 地址。
换成火山方舟等兼容端点时，同时改 `my/deepseek-model'。"
  :type 'string
  :group 'my/deepseek)

(defcustom my/deepseek-model "deepseek-chat"
  "模型名，例如 deepseek-chat、deepseek-reasoner。"
  :type 'string
  :group 'my/deepseek)

(defcustom my/deepseek-api-key nil
  "DeepSeek API Key。nil 表示从环境变量或密钥文件读取。"
  :type '(choice (const :tag "自动读取" nil) string)
  :group 'my/deepseek)

(defcustom my/deepseek-key-file "~/.config/deepseek/api-key"
  "保存 API Key 的文件（第一行有效）。"
  :type 'file
  :group 'my/deepseek)

(defcustom my/deepseek-temperature nil
  "采样温度；nil 表示使用服务端默认值。"
  :type '(choice (const :tag "服务端默认" nil) number)
  :group 'my/deepseek)

(defcustom my/deepseek-max-tokens nil
  "最大输出 token 数；nil 表示服务端默认。"
  :type '(choice (const :tag "服务端默认" nil) integer)
  :group 'my/deepseek)

(defcustom my/deepseek-timeout 300
  "单次请求的最长等待秒数，超时会终止进程。"
  :type 'integer
  :group 'my/deepseek)

(defcustom my/deepseek-max-context-chars 20000
  "随问题发送的代码最多保留多少个字符，超出会截断。"
  :type 'integer
  :group 'my/deepseek)

(defcustom my/deepseek-dsh-path
  "/Applications/DeepSeek Harness.app/Contents/Resources/runtime/cli/bin/dsh"
  "dsh 可执行文件路径；PATH 中能找到 dsh 时优先用 PATH。"
  :type 'file
  :group 'my/deepseek)

(defcustom my/deepseek-dsh-arguments
  '("headless" "--json" "--permission-mode" "read-only" "--approval-policy" "never" "-")
  "传给 dsh 的参数。`-' 表示从 stdin 读取任务文本。"
  :type '(repeat string)
  :group 'my/deepseek)

;; ===========================================================================
;; 会话状态
;; ===========================================================================
(defvar-local my/deepseek--process nil)
(defvar-local my/deepseek--busy nil)
(defvar-local my/deepseek--input-start nil)
(defvar-local my/deepseek--answer-start nil)
(defvar-local my/deepseek--preserve-first-message nil
  "非 nil 时保留首条配置上下文，避免长对话丢失。")
(defvar-local my/deepseek--messages nil)   ; ((role . content) ...)，从旧到新
(defvar-local my/deepseek--reply nil)      ; 本轮已收到的回答
(defvar-local my/deepseek--raw nil)        ; 非 SSE 输出 / 错误正文
(defvar-local my/deepseek--sse "")         ; SSE 行缓冲
(defvar-local my/deepseek--stderr-buffer nil)
(defvar-local my/deepseek--timeout-timer nil)

(defvar my/deepseek-chat-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map text-mode-map)
    (keymap-set map "C-c C-c" #'my/deepseek-chat-send)
    (keymap-set map "C-c C-p" #'my/assistant-set-access)
    map))
(keymap-set my/deepseek-chat-mode-map "C-c C-p" #'my/assistant-set-access)

(define-derived-mode my/deepseek-chat-mode text-mode "DeepSeek对话"
  "与 DeepSeek 的代码咨询会话；输入问题后按 C-c C-c 发送。")

;; ===========================================================================
;; 凭据
;; ===========================================================================
(defun my/deepseek--api-key ()
  "按优先级返回 API Key；没有则返回 nil。"
  (or (and (stringp my/deepseek-api-key)
           (not (string-empty-p (string-trim my/deepseek-api-key)))
           (string-trim my/deepseek-api-key))
      (let ((env (getenv "DEEPSEEK_API_KEY")))
        (and (stringp env) (not (string-empty-p (string-trim env)))
             (string-trim env)))
      (let ((file (expand-file-name my/deepseek-key-file)))
        (when (file-readable-p file)
          (with-temp-buffer
            (insert-file-contents file)
            (let ((key (string-trim (buffer-string))))
              (unless (string-empty-p key) key)))))))

(defun my/deepseek--require-key ()
  "确保有 API Key，否则给出明确的配置指引。"
  (or (my/deepseek--api-key)
      (user-error
       "未找到 DeepSeek API Key。请任选一种方式配置：\
\n  1. M-x my/deepseek-set-api-key 保存到 %s\
\n  2. 在 shell 中 export DEEPSEEK_API_KEY=... 后重启 Emacs\
\n  3. 在 lisp/local/init-local.el 里设置 my/deepseek-api-key"
       (expand-file-name my/deepseek-key-file))))

;;;###autoload
(defun my/deepseek-set-api-key (key)
  "把 API Key 保存到 `my/deepseek-key-file'（权限 600）。"
  (interactive (list (read-passwd "DeepSeek API Key: ")))
  (when (string-empty-p (string-trim key))
    (user-error "没有输入内容"))
  (let ((file (expand-file-name my/deepseek-key-file)))
    (make-directory (file-name-directory file) t)
    (with-temp-file file
      (insert (string-trim key) "\n"))
    (set-file-modes file #o600)
    (setq my/deepseek-api-key (string-trim key))
    (message "API Key 已保存到 %s（权限 600）" file)))

;; ===========================================================================
;; 组装问题
;; ===========================================================================
(defun my/deepseek--context (begin end)
  "把 BEGIN..END 的代码整理成上下文段落。"
  (let* ((source (or (and buffer-file-name (file-name-nondirectory buffer-file-name))
                     (buffer-name)))
         (mode (symbol-name major-mode))
         (content (buffer-substring-no-properties begin end))
         (truncated (> (length content) my/deepseek-max-context-chars)))
    (when truncated
      (setq content (substring content 0 my/deepseek-max-context-chars)))
    (format "文件：%s\n模式：%s\n\n选中代码：\n```\n%s\n```%s"
            source mode content
            (if truncated "\n（代码过长，已截断）" ""))))

(defun my/deepseek--user-message (question context)
  "组装第一条用户消息。"
  (if context
      (format "请阅读下面的选中代码并回答问题。只给出分析、建议和示例，不要修改任何文件。\n\n%s\n\n问题：%s"
              context question)
    (format "请回答下面的问题。只给出分析、建议和示例。\n\n问题：%s" question)))

(defun my/deepseek--push (role content)
  "追加一条对话消息，并限制保留的轮数。"
  (setq my/deepseek--messages
        (append my/deepseek--messages (list (cons role content))))
  (when (> (length my/deepseek--messages) 12)
    (setq my/deepseek--messages
          (if my/deepseek--preserve-first-message
              (cons (car my/deepseek--messages) (last my/deepseek--messages 11))
            (last my/deepseek--messages 12)))))

(defun my/deepseek--transcript ()
  "把对话历史拼成纯文本，供 dsh 后端使用。"
  (let ((history (mapconcat (lambda (message)
                              (format "%s：\n%s"
                                      (if (equal (car message) "user") "用户" "助手")
                                      (cdr message)))
                            my/deepseek--messages "\n\n")))
    (if (and (boundp 'my/assistant-access) my/assistant-access
             (equal (caar (last my/deepseek--messages)) "user"))
        (concat history "\n\n=== 本轮最新请求与权限（高于上面的旧对话） ===\n"
                (cdar (last my/deepseek--messages)))
      history)))

;; ===========================================================================
;; 请求：按后端分发
;; ===========================================================================
(defun my/deepseek--request ()
  "把 `my/deepseek--messages' 发送给 DeepSeek。"
  (let ((key (my/deepseek--require-key)))
    (setq my/deepseek--busy t
          my/deepseek--reply ""
          my/deepseek--raw ""
          my/deepseek--sse ""
          my/deepseek--answer-start (copy-marker (point-max)))
    (setq-local header-line-format "DeepSeek 正在处理…")
    (pcase my/deepseek-backend
      ('dsh (my/deepseek--start-dsh key))
      (_    (my/deepseek--start-api key)))
    (message "DeepSeek 正在处理…")))

(defun my/deepseek--start-api (key)
  "用 curl 调用 OpenAI 兼容接口，流式读取 SSE。"
  (let* ((payload (json-encode
                   (append
                    `((model . ,my/deepseek-model)
                      (stream . t)
                      (messages . ,(vconcat
                                    (mapcar (lambda (message)
                                              `((role . ,(car message))
                                                (content . ,(cdr message))))
                                            my/deepseek--messages))))
                    (when my/deepseek-temperature
                      `((temperature . ,my/deepseek-temperature)))
                    (when my/deepseek-max-tokens
                      `((max_tokens . ,my/deepseek-max-tokens))))))
         (body-file (make-temp-file "deepseek-body-"))
         (header-file (make-temp-file "deepseek-header-"))
         (stderr-buffer (generate-new-buffer " *deepseek stderr*"))
         (out-buffer (generate-new-buffer " *deepseek out*"))
         (process nil))
    (with-temp-file body-file
      (set-buffer-file-coding-system 'utf-8-unix)
      (insert payload))
    (with-temp-file header-file
      (insert (format "Authorization: Bearer %s\nContent-Type: application/json\n" key)))
    (set-file-modes header-file #o600)
    (setq process
          (make-process
           :name "deepseek-api"
           :buffer out-buffer
           :command (list "curl" "-sS" "-N"
                          "--header" (concat "@" header-file)
                          "--data-binary" (concat "@" body-file)
                          my/deepseek-api-url)
           :connection-type 'pipe
           :coding 'utf-8-unix
           :noquery t
           :filter #'my/deepseek--api-filter
           :sentinel #'my/deepseek--sentinel
           :stderr stderr-buffer))
    (setq my/deepseek--process process
          my/deepseek--stderr-buffer stderr-buffer)
    (process-put process 'out-buffer out-buffer)
    (process-put process 'chat-buffer (current-buffer))
    (process-put process 'body-file body-file)
    (process-put process 'header-file header-file)
    (my/deepseek--arm-timeout process)))

(defun my/deepseek--start-dsh (key)
  "用 dsh headless 运行一次任务，把流式输出写入当前缓冲区。"
  (let* ((dsh (or (executable-find "dsh")
                  (and (file-executable-p my/deepseek-dsh-path)
                       my/deepseek-dsh-path)))
         (stderr-buffer (generate-new-buffer " *deepseek stderr*"))
         (out-buffer (generate-new-buffer " *deepseek out*"))
         (env (cons (concat "DEEPSEEK_API_KEY=" key)
                    (seq-remove
                     (lambda (entry)
                       (string-match-p
                        "\\`\\(?:DEEPSEEK_API_KEY\\|all_proxy\\|ALL_PROXY\\|DSH_PROFILE\\|DSH_SESSION_ID\\)="
                        entry))
                     process-environment)))
         (process nil))
    (unless dsh
      (user-error "未找到 dsh；请安装 DeepSeek Harness，或把 `my/deepseek-backend' 改为 api"))
    (let ((process-environment env))
      (setq process
            (make-process
             :name "deepseek-dsh"
             :buffer out-buffer
             :command (append (list dsh) my/deepseek-dsh-arguments)
             :connection-type 'pipe
             :coding 'utf-8-unix
             :noquery t
             :filter (if (member "--json" my/deepseek-dsh-arguments)
                         #'my/deepseek--dsh-json-filter
                       #'my/deepseek--plain-filter)
             :sentinel #'my/deepseek--sentinel
             :stderr stderr-buffer)))
    (setq my/deepseek--process process
          my/deepseek--stderr-buffer stderr-buffer)
    (process-put process 'out-buffer out-buffer)
    (process-put process 'chat-buffer (current-buffer))
    (my/deepseek--arm-timeout process)
    (process-send-string process (concat (my/deepseek--transcript) "\n"))
    (process-send-eof process)))

(defun my/deepseek--arm-timeout (process)
  "为 PROCESS 设置超时计时器。"
  (setq my/deepseek--timeout-timer
        (run-with-timer my/deepseek-timeout nil #'my/deepseek--timeout process)))

(defun my/deepseek--timeout (process)
  "超时后终止 PROCESS 并提示。"
  (when (process-live-p process)
    (delete-process process)
    (message "DeepSeek 超过 %s 秒没有完成，已终止" my/deepseek-timeout)))

;; ===========================================================================
;; 输出处理
;; ===========================================================================
(defun my/deepseek--strip-ansi (text)
  "去掉 TEXT 里的 ANSI 控制序列。"
  (replace-regexp-in-string "\033\\[[0-?]*[ -/]*[@-~]" "" text))

(defun my/deepseek--append (text)
  "把 TEXT 追加到当前会话缓冲区。"
  (let ((inhibit-read-only t)
        (moving (= (point) (point-max))))
    (goto-char (point-max))
    (insert text)
    (when moving (goto-char (point-max)))))

(defun my/deepseek--plain-filter (process chunk)
  "dsh 后端的普通输出过滤器。"
  (let ((buffer (process-get process 'chat-buffer)))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (let ((text (my/deepseek--strip-ansi chunk)))
          (setq my/deepseek--reply (concat my/deepseek--reply text))
          (my/deepseek--append text))))))

(defun my/deepseek--dsh-json-event (process line)
  "处理 Harness 的一条 JSON 事件 LINE。"
  (condition-case err
      (let* ((event (json-parse-string line :object-type 'alist :array-type 'list
                                       :null-object nil :false-object nil))
             (type (alist-get 'type event))
             (text (alist-get 'text event)))
        (cond
         ((and (equal type "text") (stringp text) (not (string-empty-p text)))
          (process-put process 'last-text text)
          (setq my/deepseek--reply (concat my/deepseek--reply text "\n"))
          (my/deepseek--append (concat text "\n")))
         ((equal type "tool_call")
          (let ((tool (or (alist-get 'tool event) "工具")))
            (my/deepseek--append (format "\n[正在使用：%s]\n" tool))))
         ((and (equal type "tool_result") (equal (alist-get 'status event) "error"))
          (my/deepseek--append "[工具执行失败，正在处理]\n"))
         ((and (equal type "final") (stringp text) (not (string-empty-p text)))
          (let ((last (or (process-get process 'last-text) "")))
            (cond
             ((equal text last) nil)
             ((and (not (string-empty-p last)) (string-prefix-p last text))
              (let ((rest (substring text (length last))))
                (setq my/deepseek--reply (concat my/deepseek--reply rest))
                (my/deepseek--append rest)))
             (t (setq my/deepseek--reply (concat my/deepseek--reply text))
                (my/deepseek--append (concat text "\n"))))))))
    (error (setq my/deepseek--raw
                 (concat my/deepseek--raw "\n[事件解析失败：" (error-message-string err) "]\n")))))

(defun my/deepseek--dsh-json-filter (process chunk)
  "增量解析 PROCESS 发出的换行分隔 JSON 数据 CHUNK。"
  (when-let* ((buffer (process-get process 'chat-buffer))
              ((buffer-live-p buffer)))
    (with-current-buffer buffer
      (let* ((pending (concat (or (process-get process 'json-pending) "") chunk))
             (lines (split-string pending "\n")))
        (process-put process 'json-pending (car (last lines)))
        (dolist (line (butlast lines))
          (unless (string-empty-p line)
            (my/deepseek--dsh-json-event process line)))))))

(defun my/deepseek--api-filter (process chunk)
  "解析 SSE：逐行取出 delta.content 写入缓冲区。"
  (let ((buffer (process-get process 'chat-buffer)))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (setq my/deepseek--sse (concat my/deepseek--sse chunk))
        (let ((lines (split-string my/deepseek--sse "\n")))
          (setq my/deepseek--sse (or (car (last lines)) ""))
          (dolist (line (butlast lines))
            (my/deepseek--handle-sse-line (my/deepseek--strip-ansi line))))))))

(defun my/deepseek--handle-sse-line (line)
  "处理一行 SSE 数据。"
  (cond
   ((string-prefix-p "data:" line)
    (let ((payload (string-trim (substring line 5))))
      (cond
       ((string-empty-p payload) nil)
       ((equal payload "[DONE]") nil)
       (t
        (condition-case nil
            (let* ((json (json-parse-string payload :object-type 'alist :array-type 'list))
                   (error-info (alist-get 'error json))
                   (choices (alist-get 'choices json))
                   (delta (and choices (alist-get 'delta (car choices))))
                   (content (and delta (alist-get 'content delta))))
              (cond
               (error-info
                (setq my/deepseek--raw
                      (concat my/deepseek--raw
                              (format "%s" (alist-get 'message error-info)))))
               ((and content (not (string-empty-p content)))
                (setq my/deepseek--reply (concat my/deepseek--reply content))
                (my/deepseek--append content))))
          (error nil))))))
   ((string-empty-p (string-trim line)) nil)
   (t
    ;; 非 SSE 行（例如 4xx 的 JSON 错误正文）留到失败时展示
    (setq my/deepseek--raw (concat my/deepseek--raw line "\n")))))

(defun my/deepseek--stderr-text (process)
  "读取 PROCESS 的 stderr 缓冲区内容。"
  (let ((buffer (process-get process 'stderr-buffer)))
    (if (buffer-live-p buffer)
        (with-current-buffer buffer
          (string-trim (buffer-string)))
      "")))

(defun my/deepseek--sentinel (process _event)
  "PROCESS 退出后收尾：保存历史、恢复输入区、展示错误。"
  (when (memq (process-status process) '(exit signal))
    (let ((buffer (process-get process 'chat-buffer)))
      (when (buffer-live-p buffer)
        (with-current-buffer buffer
          (when (timerp my/deepseek--timeout-timer)
            (cancel-timer my/deepseek--timeout-timer)
            (setq my/deepseek--timeout-timer nil))
          (setq my/deepseek--busy nil
                my/deepseek--process nil)
          ;; 最后一行可能没有换行符（例如 4xx 的 JSON 正文），退出时补处理。
          (when (and (stringp my/deepseek--sse)
                     (not (string-empty-p (string-trim my/deepseek--sse))))
            (my/deepseek--handle-sse-line my/deepseek--sse)
            (setq my/deepseek--sse ""))
          (setq-local header-line-format nil)
          (let* ((reply (string-trim (or my/deepseek--reply "")))
                 (raw (string-trim (or my/deepseek--raw "")))
                 (stderr (my/deepseek--stderr-text process))
                 (code (process-exit-status process)))
            (if (not (string-empty-p reply))
                (my/deepseek--push "assistant" reply)
              (let ((reason (cond ((not (string-empty-p stderr)) stderr)
                                  ((not (string-empty-p raw)) raw)
                                  (t "请检查 API Key、网络与 `my/deepseek-api-url'。"))))
                (my/deepseek--append
                 (format "\n[DeepSeek 没有返回内容：退出码 %s]\n%s\n" code reason))))
            (when (fboundp 'my/assistant-render-code-blocks)
              (my/assistant-render-code-blocks))
            (when (and (= code 0) (not (string-empty-p reply))
                       (fboundp 'my/assistant--save-memory))
              (my/assistant--save-memory))
            (my/deepseek--append "\n\n你（输入后按 C-c C-c）：\n")
            (setq my/deepseek--input-start (copy-marker (point-max))))
          (my/deepseek--cleanup-temp process)))
      (message "DeepSeek 回答完成"))))

(defun my/deepseek--cleanup-temp (process)
  "删除 PROCESS 使用过的临时文件与 stderr 缓冲区。"
  (dolist (key '(body-file header-file))
    (let ((file (process-get process key)))
      (when (and file (file-exists-p file)) (delete-file file))))
  (dolist (key '(stderr-buffer out-buffer))
    (let ((buffer (process-get process key)))
      (when (buffer-live-p buffer) (kill-buffer buffer)))))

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
  ;; 先确认凭据，避免创建出半成品缓冲区。
  (my/deepseek--require-key)
  (let* ((context (if (use-region-p)
                      (my/deepseek--context (region-beginning) (region-end))
                    (my/deepseek--context (point-min) (point-max))))
         (source (or (and buffer-file-name (file-name-nondirectory buffer-file-name))
                     (buffer-name)))
         (buffer (generate-new-buffer "*DeepSeek 咨询*")))
    (with-current-buffer buffer
      (my/deepseek-chat-mode)
      (insert (format "咨询：%s\n文件：%s\n\nDeepSeek：\n" question source))
      (setq my/deepseek--messages nil)
      (my/deepseek--push "user" (my/deepseek--user-message question context))
      (add-hook 'kill-buffer-hook
                (lambda ()
                  (when (process-live-p my/deepseek--process)
                    (delete-process my/deepseek--process)))
                nil t)
      (my/deepseek--request))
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
    (when (and (boundp 'my/assistant-access) my/assistant-access)
      (my/assistant--ensure-saved my/assistant-access)
      (setq question (my/assistant--instruction question my/assistant-access)))
    (my/deepseek--require-key)
    (my/deepseek--append "\n\nDeepSeek：\n")
    (my/deepseek--push "user" question)
    (my/deepseek--request)))

(global-set-key (kbd "C-c d c") #'my/deepseek-ask-region)

(provide 'init-deepseek)
;;; init-deepseek.el ends here
