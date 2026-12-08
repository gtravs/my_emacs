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
                    (params . ((cwd . ,(process-get process 'cwd)) (sandbox . "read-only")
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
                (my/codex-chat-write process "\n\n你（输入后按 C-c C-c）：\n")
                (when (buffer-live-p (process-buffer process))
                  (with-current-buffer (process-buffer process)
                    (setq my/codex-chat-busy nil
                          my/codex-chat-input-start (copy-marker (point-max))))))))
          (error (my/codex-chat-write process (format "\n[流式消息解析失败：%s]\n" (error-message-string err)))))))))

;;;###autoload
(defun my/codex-ask-region (begin end question)
  "把选区和问题发送给 Codex，实时显示并支持后续追问。"
  (interactive
   (progn
     (unless (use-region-p) (user-error "请先选中要咨询的代码"))
     (list (region-beginning) (region-end) (read-string "咨询 Codex: "))))
  (when (string-empty-p (string-trim question)) (user-error "请输入问题"))
  (let* ((codex (or (executable-find "codex")
                    (let ((fallback "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"))
                      (when (file-executable-p fallback) fallback))))
         (source (or (and buffer-file-name (file-name-nondirectory buffer-file-name)) (buffer-name)))
         (content (buffer-substring-no-properties begin end))
         (cwd (if (file-remote-p default-directory) (expand-file-name "~/") default-directory))
         (prompt (format "请针对以下用户选中的代码回答问题。只提供建议和解释，不要修改文件。\n文件名：%s\n问题：%s\n\n选中内容：\n%s" source question content)))
    (unless codex (user-error "未找到 codex；请确保已安装并加入 PATH"))
    (let ((output (generate-new-buffer "*Codex 咨询*"))
          (log-buffer (generate-new-buffer " *Codex 服务日志*")))
      (with-current-buffer output
        (my/codex-chat-mode)
        (insert (format "咨询：%s\n文件：%s\n\nCodex：\n" question source))
        (let ((process (make-process
                        :name "codex-chat" :buffer output :stderr log-buffer
                        :command (list codex "app-server") :coding 'utf-8-unix
                        :connection-type 'pipe :noquery t :filter #'my/codex-chat-filter
                        :sentinel (lambda (proc event)
                                    (when (memq (process-status proc) '(exit signal))
                                      (my/codex-chat-write proc (format "\n[Codex 会话结束：%s]\n" (string-trim event)))
                                      (when (buffer-live-p (process-get proc 'log-buffer))
                                        (when (buffer-live-p (process-buffer proc))
                                          (with-current-buffer (process-buffer proc)
                                            (goto-char (point-max))
                                            (insert (with-current-buffer (process-get proc 'log-buffer) (buffer-string)))))
                                        (kill-buffer (process-get proc 'log-buffer))))))))
          (setq my/codex-chat-process process)
          (process-put process 'log-buffer log-buffer)
          (process-put process 'cwd cwd)
          (process-put process 'initial-prompt prompt)
          (my/codex-chat-request process '((id . 1) (method . "initialize")
                                            (params . ((clientInfo . ((name . "emacs") (version . "1.0")))))))
          (add-hook 'kill-buffer-hook (lambda () (when (process-live-p my/codex-chat-process) (delete-process my/codex-chat-process))) nil t)))
      (pop-to-buffer output))))

(global-set-key (kbd "C-c a c") #'my/codex-ask-region)

(provide 'init-codex)
;;; init-codex.el ends here
