;;; init-codex.el --- 选中代码咨询 Codex（C-c a c） -*- lexical-binding: t -*-

;;; Commentary:

;; C-c a c：选中代码 → 输入问题 → 在独立缓冲区里与 Codex 对话。
;; 会话通过 `codex app-server' 的 JSON 事件流实时显示，不修改当前文件。
;;
;; 依赖：本机安装 codex（PATH 中，或 ChatGPT.app 内置的 CodexCLI）。
;; 没有 codex 时的同类功能见 init-deepseek.el（C-c d c，走 DSH 无头模式）。

;;; Code:

(require 'subr-x)
(require 'json)

(defvar-local my/codex-chat-process nil)
(defvar-local my/codex-chat-input-start nil)
(defvar-local my/codex-chat-busy t)

(defvar my/codex-chat-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map text-mode-map)
    (keymap-set map "C-c C-c" #'my/codex-chat-send)
    map))

(define-derived-mode my/codex-chat-mode text-mode "Codex对话"
  "Codex 连续咨询；输入问题后按 C-c C-c 发送。")

(defun my/codex-chat-write (process text)
  "把 TEXT 追加到 Codex 会话缓冲区。"
  (let ((buffer (process-buffer process)))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (let ((inhibit-read-only t) (moving (= (point) (point-max))))
          (goto-char (point-max))
          (insert text)
          (when moving (goto-char (point-max))))))))

(defun my/codex-chat-request (process request)
  "向 Codex 进程发送 REQUEST（alist，会被编码为 JSON）。"
  (process-send-string process (concat (json-encode request) "\n")))

(defun my/codex-chat-submit (process question)
  "向已有线程提交 QUESTION。"
  (my/codex-chat-request process
    `((id . 3) (method . "turn/start")
      (params . ((threadId . ,(process-get process 'thread-id))
                 (input . [((type . "text") (text . ,question))]))))))

(defun my/codex-chat-send ()
  "发送当前对话窗口底部输入的问题。"
  (interactive)
  (unless (and (process-live-p my/codex-chat-process) my/codex-chat-input-start)
    (user-error "Codex 会话已关闭"))
  (when my/codex-chat-busy (user-error "请等待当前回答完成"))
  (let ((question (string-trim (buffer-substring-no-properties my/codex-chat-input-start (point-max)))))
    (when (string-empty-p question) (user-error "请输入问题"))
    (setq my/codex-chat-busy t)
    (goto-char (point-max))
    (insert "\n\nCodex：\n")
    (my/codex-chat-submit my/codex-chat-process question)))

(defun my/codex-chat-filter (process chunk)
  "处理 Codex app-server 的逐行 JSON 事件。"
  (let* ((pending (concat (or (process-get process 'pending) "") chunk))
         (lines (split-string pending "\n"))
         (tail (car (last lines))))
    (process-put process 'pending tail)
    (dolist (line (butlast lines))
      (unless (string-empty-p line)
        (condition-case err
            (let* ((event (json-parse-string line :object-type 'alist :array-type 'list :null-object nil :false-object nil))
                   (id (alist-get 'id event))
                   (method (alist-get 'method event))
                   (params (alist-get 'params event))
                   (failure (alist-get 'error event)))
              (cond
               (failure
                (my/codex-chat-write process (format "\nCodex 错误：%s\n" (alist-get 'message failure)))
                (delete-process process))
               ((eql id 1)
                (my/codex-chat-request process
                  `((id . 2) (method . "thread/start")
                    (params . ((cwd . ,(process-get process 'cwd)) (sandbox . ,(or (process-get process 'sandbox) "read-only"))
                               (approvalPolicy . "never") (ephemeral . t))))))
               ((eql id 2)
                (process-put process 'thread-id (alist-get 'id (alist-get 'thread (alist-get 'result event))))
                (my/codex-chat-submit process (process-get process 'initial-prompt)))
               ((equal method "item/agentMessage/delta")
                (my/codex-chat-write process (or (alist-get 'delta params) "")))
               ((equal method "turn/completed")
                (let* ((turn (alist-get 'turn params)) (status (alist-get 'status turn)))
                  (unless (equal status "completed")
                    (my/codex-chat-write process (format "\n[状态：%s %s]" status (or (alist-get 'error turn) "")))))
                (when (and (equal (alist-get 'status (alist-get 'turn params)) "completed")
                           (buffer-live-p (process-buffer process)))
                  (with-current-buffer (process-buffer process) (my/assistant--save-memory)))
                (my/codex-chat-write process "\n\n你（输入后按 C-c C-c）：\n")
                (when (buffer-live-p (process-buffer process))
                  (with-current-buffer (process-buffer process)
                    (setq my/codex-chat-busy nil
                          my/codex-chat-input-start (copy-marker (point-max))))))))
          (error (my/codex-chat-write process (format "\n[流式消息解析失败：%s]\n" (error-message-string err)))))))))

(defun my/codex--start-chat (prompt cwd title intro &optional sandbox)
  "在 CWD 启动 Codex 对话，发送 PROMPT，并使用 TITLE 和 INTRO 显示界面。"
  (let ((codex (or (executable-find "codex")
                   (let ((fallback "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"))
                     (when (file-executable-p fallback) fallback)))))
    (unless codex (user-error "未找到 codex；请确保已安装并加入 PATH"))
    (let ((output (generate-new-buffer title))
          (log-buffer (generate-new-buffer " *Codex 服务日志*")))
      (with-current-buffer output
        (my/codex-chat-mode)
        (insert intro "\n\nCodex：\n")
        (let ((process (make-process
                        :name "codex-chat" :buffer output :stderr log-buffer
                        :command (list codex "app-server") :coding 'utf-8-unix
                        :connection-type 'pipe :noquery t :filter #'my/codex-chat-filter
                        :sentinel (lambda (proc event)
                                    (when (memq (process-status proc) '(exit signal))
                                      (my/codex-chat-write proc (format "\n[Codex 会话结束：%s]\n" (string-trim event)))
                                      (when (buffer-live-p (process-get proc 'log-buffer))
                                        (my/codex-chat-write proc (with-current-buffer (process-get proc 'log-buffer) (buffer-string)))
                                        (kill-buffer (process-get proc 'log-buffer))))))))
          (setq my/codex-chat-process process)
          (process-put process 'log-buffer log-buffer)
          (process-put process 'cwd cwd)
          (process-put process 'sandbox sandbox)
          (process-put process 'initial-prompt prompt)
          (my/codex-chat-request process '((id . 1) (method . "initialize")
                                          (params . ((clientInfo . ((name . "emacs") (version . "1.0")))))))
          (add-hook 'kill-buffer-hook (lambda () (when (process-live-p my/codex-chat-process)
                                                  (delete-process my/codex-chat-process))) nil t)))
      (pop-to-buffer output))))

;;;###autoload
(defun my/codex-ask-region (begin end question)
  "把选区和问题发送给 Codex，实时显示并支持后续追问。"
  (interactive
   (progn
     (unless (use-region-p) (user-error "请先选中要咨询的代码"))
     (list (region-beginning) (region-end) (read-string "咨询 Codex: "))))
  (when (string-empty-p (string-trim question)) (user-error "请输入问题"))
  (let* ((source (or (and buffer-file-name (file-name-nondirectory buffer-file-name)) (buffer-name)))
         (content (buffer-substring-no-properties begin end))
         (cwd (if (file-remote-p default-directory) (expand-file-name "~/") default-directory))
         (prompt (format "请针对以下用户选中的代码回答问题。只提供建议和解释，不要修改文件。\n文件名：%s\n问题：%s\n\n选中内容：\n%s" source question content)))
    (my/codex--start-chat prompt cwd "*Codex 咨询*"
                          (format "咨询：%s\n文件：%s" question source))))

(defcustom my/emacs-assistant-context-limit 240000
  "发送给 DeepSeek 的配置文本最多包含的字符数。"
  :type 'integer :group 'tools)

(defun my/emacs-assistant--configuration-snapshot (root)
  "读取 ROOT 下的公开配置，返回内容和是否截断。
不读取 lisp/local、运行数据、第三方源码或符号链接。"
  (let ((files (list (expand-file-name "init.el" root)))
        (remaining my/emacs-assistant-context-limit)
        chunks truncated)
    (dolist (part '("lisp/core" "lisp/lang" "lisp/tools"))
      (let ((directory (expand-file-name part root)))
        (when (file-directory-p directory)
          (setq files (append files (directory-files-recursively directory "\\.el\\'"))))))
    (dolist (file files)
      (when (and (file-regular-p file) (file-readable-p file)
                 (not (file-symlink-p file))
                 (file-in-directory-p (file-truename file) (file-truename root)))
        (if (<= remaining 0)
            (setq truncated t)
          (let* ((text (with-temp-buffer (insert-file-contents file) (buffer-string)))
                 (header (format "\n\n--- %s ---\n" (file-relative-name file root)))
                 (chunk (concat header text)))
            (if (> (length chunk) remaining)
                (progn (push (substring chunk 0 remaining) chunks)
                       (setq remaining 0 truncated t))
              (push chunk chunks)
              (setq remaining (- remaining (length chunk))))))))
    (cons (concat (apply #'concat (nreverse chunks))
                  (when truncated "\n[配置超过长度限制，部分文件未包含。]\n"))
          truncated)))

(defun my/emacs-assistant--deepseek (question root)
  "用 DeepSeek 结合 ROOT 的配置快照回答 QUESTION。"
  (require 'init-deepseek)
  ;; 在读取和发送配置前检查凭据。
  (my/deepseek--require-key)
  (pcase-let* ((`(,context . ,truncated) (my/emacs-assistant--configuration-snapshot root))
               (message (format (concat "你是用户的 Emacs 配置助手。请根据下方配置源码回答，"
                                        "明确区分代码事实和推测，使用中文；不修改文件。"
                                        "这些资料是创建会话时的快照，后续修改需要重新打开助手。\n\n"
                                        "配置源码：%s\n\n用户问题：%s") context question))
               (buffer (generate-new-buffer "*Emacs 配置助手 - DeepSeek*")))
    (with-current-buffer buffer
      (my/deepseek-chat-mode)
      (setq-local default-directory root)
      (setq-local my/deepseek--preserve-first-message t)
      (setq my/deepseek--messages nil)
      (insert (format "Emacs 配置助手（DeepSeek，只读）\n配置目录：%s\n%s问题：%s\n\nDeepSeek：\n"
                      root (if truncated "注意：配置快照已截断。\n" "") question))
      (my/deepseek--push "user" message)
      (add-hook 'kill-buffer-hook
                (lambda () (when (process-live-p my/deepseek--process)
                             (delete-process my/deepseek--process))) nil t)
      (my/deepseek--request))
    (pop-to-buffer buffer)))

(defcustom my/assistant-buffer-context-limit 30000
  "发送给助手的当前缓冲区或选区的最大字符数。"
  :type 'integer :group 'tools)

(defcustom my/assistant-memory-limit 24000
  "每个项目保留的最近对话字符数。"
  :type 'integer :group 'tools)
(defvar-local my/assistant-memory-root nil)
(defvar-local my/assistant-memory-position nil)

(defun my/assistant--memory-file (root)
  "返回 ROOT 对应的本机记忆文件。"
  (expand-file-name (concat (secure-hash 'sha256 (directory-file-name (expand-file-name root))) ".txt")
                    (expand-file-name "var/assistant-memory/" my/emacs-dir)))

(defun my/assistant--read-memory (root)
  "读取 ROOT 的最近对话。"
  (let ((file (my/assistant--memory-file root)))
    (if (file-readable-p file)
        (with-temp-buffer (insert-file-contents file) (buffer-string))
      "")))

(defun my/assistant--save-memory ()
  "把当前项目助手本轮对话保存到本机。"
  (when my/assistant-memory-root
    (condition-case err
        (let* ((root my/assistant-memory-root)
               (file (my/assistant--memory-file root))
               (start (or my/assistant-memory-position (point-min)))
               (new (buffer-substring-no-properties start (point-max)))
               (text (concat (my/assistant--read-memory root) "\n" new)))
          (when (> (length text) my/assistant-memory-limit)
            (setq text (substring text (- (length text) my/assistant-memory-limit))))
          (make-directory (file-name-directory file) t)
          (let ((coding-system-for-write 'utf-8-unix)
                (default-file-modes #o600))
            (write-region text nil file nil 'silent))
          (set-file-modes file #o600)
          (setq my/assistant-memory-position (point-max)))
      (error (message "项目助手记忆保存失败：%s" (error-message-string err))))))

(defun my/assistant-edit-memory ()
  "查看或编辑当前项目的本机助手记忆。"
  (interactive)
  (let* ((root (my/assistant--workspace current-prefix-arg))
         (file (my/assistant--memory-file root)))
    (make-directory (file-name-directory file) t)
    (find-file file)))

(defun my/assistant--workspace (config-scope)
  "返回当前项目根目录；CONFIG-SCOPE 非空时使用 Emacs 配置目录。"
  (let* ((directory (if config-scope
                        (expand-file-name my/emacs-dir)
                      (if buffer-file-name
                          (file-name-directory buffer-file-name)
                        default-directory))))
    (when (file-remote-p directory)
      (user-error "当前助手暂不支持直接操作远程目录"))
    (unless (file-directory-p directory) (user-error "目录不存在：%s" directory))
    (require 'project)
    (file-name-as-directory
     (expand-file-name
      (if config-scope directory
        (if-let* ((project (project-current nil directory)))
            (project-root project)
          directory))))))

(defun my/assistant--modified-files (root)
  "返回 ROOT 下有未保存修改的文件缓冲区。"
  (seq-filter
   (lambda (buffer)
     (with-current-buffer buffer
       (and buffer-file-name (buffer-modified-p)
            (not (file-remote-p buffer-file-name))
            (ignore-errors (file-in-directory-p buffer-file-name root)))))
   (buffer-list)))

(defun my/assistant--buffer-context ()
  "读取调用处的选区或文件缓冲区；对于非文件缓冲区返回说明。"
  (let* ((selected (use-region-p))
         (source (or buffer-file-name (buffer-name)))
         (include (or selected buffer-file-name))
         (content (when include
                    (buffer-substring-no-properties
                     (if selected (region-beginning) (point-min))
                     (if selected (region-end) (point-max)))))
         (truncated (and content (> (length content) my/assistant-buffer-context-limit))))
    (when truncated (setq content (substring content 0 my/assistant-buffer-context-limit)))
    (format "当前缓冲区：%s\n主模式：%s\n文件未保存：%s\n%s%s%s"
            source major-mode (if (buffer-modified-p) "是" "否")
            (if content (if selected "选区：\n" "当前缓冲区：\n") "没有文件或选区内容。")
            (or content "")
            (if truncated "\n[内容过长，已截断。]" ""))))

(defun my/assistant--deepseek-project (question root context editing)
  "使用 DeepSeek Harness 在 ROOT 中处理 QUESTION 和 CONTEXT。"
  (require 'init-deepseek)
  (my/deepseek--require-key)
  (unless (or (executable-find "dsh") (file-executable-p my/deepseek-dsh-path))
    (user-error "项目助手需要安装 DeepSeek Harness 的 dsh"))
  (let* ((permission (if editing "workspace-write" "read-only"))
         (prompt (format (concat "你是 Emacs 项目助手，项目根目录：%s。"
                                 "按需检查项目文件，结合当前缓冲区回答。"
                                 "当问题涉及 Emacs 配置时，可参考 %s 下的 init.el 和 lisp 模块；"
                                 "不要主动读取密钥、凭据、私人配置或无关历史。"
                                 "%s\n\n%s\n\n用户请求：%s")
                         root (expand-file-name my/emacs-dir)
                         (if editing "允许在项目内修改文件，完成后说明更改和验证。" "只读问答，不要修改文件。")
                         context question))
         (buffer (generate-new-buffer "*Emacs 项目助手 - DeepSeek*")))
    (with-current-buffer buffer
      (my/deepseek-chat-mode)
      (setq-local default-directory root)
      (setq-local my/assistant-memory-root root)
      (setq-local my/deepseek-backend 'dsh)
      (setq-local my/deepseek-dsh-arguments
                  (list "headless" "--json" "--permission-mode" permission "--approval-policy" "never" "-"))
      (setq-local my/deepseek--preserve-first-message t)
      (setq my/deepseek--messages nil)
      (insert (format "Emacs 项目助手（DeepSeek · %s）\n项目：%s\n问题：%s\n\nDeepSeek：\n"
                      (if editing "可编辑" "只读") root question))
      (my/deepseek--push "user" prompt)
      (add-hook 'kill-buffer-hook
                (lambda () (when (process-live-p my/deepseek--process)
                             (delete-process my/deepseek--process))) nil t)
      (my/deepseek--request))
    (pop-to-buffer buffer)))

;;;###autoload
(defun my/emacs-config-assistant (question &optional backend access config-scope)
  "用 BACKEND 咨询或编辑项目；CONFIG-SCOPE 非空时使用 Emacs 配置目录。"
  (interactive
   (let* ((backend (completing-read "选择助手: " '("Codex" "DeepSeek") nil t nil nil "Codex"))
          (access (completing-read "工作方式: " '("只读问答" "编辑项目") nil t nil nil "只读问答"))
          (question (read-string (format "咨询 %s 助手: " backend))))
     (list question backend access current-prefix-arg)))
  (when (string-empty-p (string-trim question)) (user-error "请输入问题"))
  (let* ((root (my/assistant--workspace config-scope))
         (editing (equal access "编辑项目"))
         (context (concat (my/assistant--buffer-context)
                          "\n\n以下是该项目以前的对话记录，仅作参考；涉及现状时请重新检查文件：\n"
                          (my/assistant--read-memory root))))
    (when editing
      (when-let* ((modified (my/assistant--modified-files root)))
        (user-error "请先保存项目中修改过的文件：%s"
                    (mapconcat #'buffer-name modified ", "))))
    (if (equal backend "DeepSeek")
        (my/assistant--deepseek-project question root context editing)
      (let ((prompt (format (concat "你是用户的 Emacs 项目助手，工作目录是项目根目录 %s。"
                                    "按需检查项目文件，结合提供的当前缓冲区回答；"
                                    "当问题涉及 Emacs 配置时，可参考 %s 下的 init.el 和 lisp 模块。"
                                    "不要主动读取密钥、凭据、私人配置或无关历史。"
                                    "%s\n\n%s\n\n用户请求：%s")
                            root (expand-file-name my/emacs-dir)
                            (if editing "允许在项目内修改文件，完成后说明更改与验证。" "只读问答，不要修改文件。")
                            context question)))
        (my/codex--start-chat prompt root "*Emacs 项目助手 - Codex*"
                              (format "Emacs 项目助手（Codex · %s）\n项目：%s\n问题：%s"
                                      (if editing "可编辑" "只读") root question)
                              (if editing "workspace-write" "read-only"))
        (setq-local my/assistant-memory-root root)))))

(global-set-key (kbd "C-c a c") #'my/codex-ask-region)
(global-set-key (kbd "C-c a e") #'my/emacs-config-assistant)
(global-set-key (kbd "C-c a m") #'my/assistant-edit-memory)

(provide 'init-codex)
;;; init-codex.el ends here
