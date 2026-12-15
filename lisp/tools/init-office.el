;;; init-office.el --- Office 表格入口 -*- lexical-binding: t; -*-

(use-package exc :ensure t :defer t)

(defun my/office-load-sheet (&optional xlsx)
  "加载 Emacs 表格；当 XLSX 非空时加载 Excel 模块。"
  (unless (require 'exc nil t)
    (user-error "未安装 exc 表格插件，请检查包安装"))
  (let* ((library (locate-library "exc"))
         (plugins (and library (expand-file-name "plugins" (file-name-directory library)))))
    (when (and plugins (file-directory-p plugins)) (add-to-list 'load-path plugins)))
  (when xlsx
    (unless (require 'exc-xlsx nil t) (user-error "找不到 exc 的 Excel 支持模块"))
    (condition-case err (exc-xlsx--ensure-module)
      (error (user-error "Excel 原生模块未就绪：%s" (error-message-string err))))))

(defun my/office-grid-open (file)
  "创建或打开 FILE 对应的 Emacs 表格。"
  (interactive (list (read-file-name "创建或打开 .grid 表格：" nil nil nil nil
                                      (lambda (path) (or (file-directory-p path)
                                                         (string-suffix-p ".grid" path t))))))
  (unless (string-suffix-p ".grid" file t) (setq file (concat file ".grid")))
  (my/office-load-sheet)
  (exc-find-file file))

(defun my/office-excel-open (file)
  "在 Emacs 中打开 FILE 对应的 Excel 工作簿。"
  (interactive (list (read-file-name "打开 Excel .xlsx：" nil nil t nil
                                      (lambda (path) (or (file-directory-p path)
                                                         (string-suffix-p ".xlsx" path t))))))
  (unless (string-suffix-p ".xlsx" file t) (user-error "请选择 .xlsx 文件"))
  (when (file-remote-p file) (user-error "请先将 Excel 文件下载到本机再打开"))
  (my/office-load-sheet t)
  (exc-xlsx-find-file file))

(defun my/office-excel-export ()
  "将当前 Emacs 表格导出为 Excel 文件。"
  (interactive)
  (my/office-load-sheet t)
  (unless (bound-and-true-p exc--data-source) (user-error "请先打开一个 Emacs 表格"))
  (call-interactively #'exc-xlsx-export))

(defcustom my/office-local-directory
  (expand-file-name "var/office-web/" user-emacs-directory)
  "本机网页 Office 的静态文件目录。"
  :type 'directory :group 'applications)

(defvar my/office-local-process nil "本机 Office 服务进程。")
(defvar my/office-local-port nil "本机 Office 服务实际监听的端口。")
(defvar my/office-local-output "" "服务启动时的输出。")
(defvar my/office-staging-directory nil "本次会话的私有 Office 文件临时目录。")
(defvar my/office-previous-servers nil "重新加载配置前仍为已打开标签服务的进程。")

(defcustom my/office-auto-start t
  "非空时随图形版 Emacs 在后台启动本地 Office。"
  :type 'boolean :group 'applications)
(defvar my/office-startup-timer nil)
(defvar my/office-persistent-directory
  (expand-file-name "var/office-sessions/" user-emacs-directory))
(defvar my/office-port-file
  (expand-file-name "var/office-sessions/port" user-emacs-directory))

(defun my/office-staging-directory ()
  "返回本机私有 Office 会话目录，供重启后恢复已保存的文档链接。"
  (let ((directory (expand-file-name my/office-persistent-directory)))
    (unless (file-directory-p directory) (make-directory directory t))
    (set-file-modes directory #o700)
    (setq my/office-staging-directory directory)))

(defun my/office-preferred-port ()
  "读取上次服务端口；缺失或格式无效时让系统分配。"
  (condition-case nil
      (with-temp-buffer
        (insert-file-contents my/office-port-file)
        (let ((text (string-trim (buffer-string))))
          (if (and (string-match-p "\\`[0-9]+\\'" text)
                   (< 1023 (string-to-number text) 65536))
              (string-to-number text) 0)))
    (file-error 0)))

(defun my/office-record-port (port)
  "将 PORT 写入仅当前用户可访问的状态文件。"
  (let* ((dir (my/office-staging-directory))
         (temp (make-temp-file (expand-file-name ".port-" dir))))
    (unwind-protect
        (progn (set-file-modes temp #o600)
               (with-temp-file temp (insert (number-to-string port) "\n"))
               (set-file-modes temp #o600)
               (rename-file temp my/office-port-file t) (setq temp nil))
      (when (and temp (file-exists-p temp)) (delete-file temp)))))

;; 旧配置注册过临时目录清理；持久会话需保留。
(remove-hook 'kill-emacs-hook #'my/office-cleanup-staging)

(defun my/office-document-p (file)
  "FILE 是本地网页 Office 支持的 Word、Excel 或 PowerPoint 文件。"
  (and (stringp file)
       (string-match-p "\\.\\(?:docx?\\|xlsx?\\|pptx?\\)\\'" (downcase file))))

(defun my/office-random-token ()
  "生成供本地临时文件路径使用的随机令牌。"
  (let ((default-directory temporary-file-directory))
    (with-temp-buffer
      (unless (and (file-executable-p "/usr/bin/openssl")
                   (eq 0 (process-file "/usr/bin/openssl" nil t nil "rand" "-hex" "16")))
        (user-error "无法生成本地 Office 临时访问令牌"))
      (let ((token (string-trim (buffer-string))))
        (unless (string-match-p "\\`[0-9a-f]\\{32\\}\\'" token)
          (user-error "本地 Office 临时访问令牌无效"))
        token))))

(defun my/office-local-process-filter (_process output)
  "从服务 OUTPUT 中取得本机监听端口。"
  (setq my/office-local-output (concat my/office-local-output output))
  (when (string-match "OFFICE_PORT=\\([0-9]+\\)" my/office-local-output)
    (setq my/office-local-port (string-to-number (match-string 1 my/office-local-output)))))

(defun my/office-local-server ()
  "启动或复用只监听本机的 Office 服务，返回服务地址。"
  (let ((staging (my/office-staging-directory)))
    ;; 保留旧服务，避免中断用户已经打开的网页及其未保存编辑。
    (when (and (process-live-p my/office-local-process)
               (not (equal (process-get my/office-local-process 'office-staging) staging)))
      (push my/office-local-process my/office-previous-servers)
      (setq my/office-local-process nil my/office-local-port nil))
    (unless (and (process-live-p my/office-local-process) my/office-local-port)
    (let ((server (expand-file-name "scripts/office-server.py" user-emacs-directory))
          (python (or (executable-find "python3") (user-error "找不到 Python 3")))
          (default-directory temporary-file-directory))
      (unless (file-readable-p (expand-file-name "editor.html" my/office-local-directory))
        (user-error "本地 Office 尚未安装：%s" my/office-local-directory))
      (unless (file-readable-p server) (user-error "本地 Office 服务脚本不存在"))
      (setq my/office-local-port nil my/office-local-output ""
            my/office-local-process
            (make-process :name "local-office" :buffer nil :noquery t
                          :command (list python "-u" server my/office-local-directory staging
                                         (number-to-string (my/office-preferred-port)))
                          :connection-type 'pipe :filter #'my/office-local-process-filter))
      (process-put my/office-local-process 'office-staging staging)
      (let ((deadline (+ (float-time) 5)))
        (while (and (not my/office-local-port) (process-live-p my/office-local-process)
                    (< (float-time) deadline))
          (accept-process-output my/office-local-process 0.1)))
      (unless (and (process-live-p my/office-local-process) my/office-local-port)
        (when (process-live-p my/office-local-process) (delete-process my/office-local-process))
        (user-error "本地 Office 服务启动失败：%s" my/office-local-output))))
    (my/office-record-port my/office-local-port)
    (format "http://127.0.0.1:%d/zh-CN/" my/office-local-port)))

(defun my/office-open-local-browser (url)
  "用 EGFX 的本地配置打开 URL，不跟随 Mesh 远程浏览器会话。"
  (unless (fboundp 'egfx-browser--open-with-options) (require 'egfx-browser))
  (if (fboundp 'egfx-browser--open-with-options)
      (egfx-browser--open-with-options url :profile-name "default" :other-window t)
    (my/embedded-browser-open url)))

(defun my/office-service-start ()
  "启动或复用本地 Office 服务。"
  (interactive)
  (message "本地 Office 服务已启动：%s" (my/office-local-server)))

(defun my/office-service-status ()
  "显示本地 Office 的服务状态。"
  (interactive)
  (message "%s" (if (and (process-live-p my/office-local-process) my/office-local-port)
                    (format "本地 Office 正在运行：127.0.0.1:%d" my/office-local-port)
                  "本地 Office 未运行；可使用 C-c x → 服务管理 → 启动服务")))

(defun my/office-service-restart ()
  "启动新的 Office 服务，保留已有服务以保护打开的文档。"
  (interactive)
  (when (process-live-p my/office-local-process)
    (push my/office-local-process my/office-previous-servers)
    (setq my/office-local-process nil my/office-local-port nil))
  ;; 老服务可能占用原端口；新服务自动选择空闲端口，老标签继续可用。
  (my/office-local-server)
  (message "新 Office 服务已启动；旧服务保留给已打开的文档"))

(defun my/office-service-menu ()
  "管理本地 Office 后台服务。"
  (interactive)
  (pcase (completing-read "Office 服务：" '("启动服务" "查看状态" "重启服务") nil t)
    ("启动服务" (my/office-service-start))
    ("查看状态" (my/office-service-status))
    ("重启服务" (my/office-service-restart))))

(defun my/office-auto-start-service ()
  "仅在本地编辑器存在时异步启动，不打开浏览器。"
  (setq my/office-startup-timer nil)
  (when (and my/office-auto-start (display-graphic-p) (eq system-type 'darwin)
             (file-readable-p (expand-file-name "editor.html" my/office-local-directory)))
    (condition-case err (my/office-local-server)
      (error (message "本地 Office 自动启动失败：%s" (error-message-string err))))))

(defun my/office-schedule-auto-start ()
  (when (and my/office-auto-start (not (timerp my/office-startup-timer)))
    (setq my/office-startup-timer (run-with-idle-timer 1 nil #'my/office-auto-start-service))))
(add-hook 'emacs-startup-hook #'my/office-schedule-auto-start)

(defun my/office-web-open ()
  "用 EGFX 打开只在本机运行的网页 Office。"
  (interactive)
  (unless (and (display-graphic-p) (eq system-type 'darwin))
    (user-error "网页 Office 需要图形版 Emacs 和 EGFX 浏览器"))
  (unless (fboundp 'my/embedded-browser-open) (require 'init-browse))
  (require 'json)
  (let* ((home (my/office-local-server))
         (base (replace-regexp-in-string "/zh-CN/\\'" "" home))
         (token (my/office-random-token))
         (dir (expand-file-name token (my/office-staging-directory))))
    (make-directory dir nil)
    (set-file-modes dir #o700)
    (let ((coding-system-for-write 'utf-8-unix))
      (with-temp-file (expand-file-name "manifest.json" dir)
        (insert (json-encode '((kind . "home"))))))
    (set-file-modes (expand-file-name "manifest.json" dir) #o600)
    (my/office-open-local-browser (format "%s/_office-home/%s" base token))))

(defun my/office-web-new (kind)
  "在本地 Office 中新建 KIND 类型的文档。"
  (unless (member kind '("docx" "xlsx" "pptx")) (user-error "未知 Office 类型"))
  (unless (and (display-graphic-p) (eq system-type 'darwin))
    (user-error "本地 Office 需要图形版 Emacs 和 EGFX 浏览器"))
  (require 'url-util)
  (unless (fboundp 'my/embedded-browser-open) (require 'init-browse))
  (let* ((home (my/office-local-server))
         (base (replace-regexp-in-string "/zh-CN/\\'" "" home)))
    (my/office-open-local-browser (format "%s/editor?locale=zh-CN&new=%s" base kind))))

(defun my/office-home-open-file (file)
  "从 Office 主页选择 FILE，Office 文档保存到原文件。"
  (interactive (list (read-file-name "打开本地文件：" nil nil t)))
  (if (my/office-document-p file)
      (my/office-web-open-file file)
    (find-file file)))

(defun my/office-web-open-file (file)
  "使用本地 Office 打开 FILE，并为新格式提供保存回原文件。"
  (interactive (list (read-file-name "打开 Office 文件：" nil nil t)))
  (unless (my/office-document-p file) (user-error "请选择 Word、Excel 或 PPT 文件"))
  (unless (and (display-graphic-p) (eq system-type 'darwin))
    (user-error "本地 Office 需要图形版 Emacs 和 EGFX 浏览器"))
  (when (file-remote-p file) (user-error "请先将远程 Office 文件下载到本机"))
  (setq file (file-truename file))
  (unless (and (file-regular-p file) (file-readable-p file)) (user-error "文件不存在或不可读取：%s" file))
  (when (> (file-attribute-size (file-attributes file)) (* 100 1024 1024))
    (user-error "网页 Office 最多支持 100 MiB 文件"))
  (let ((buffer (get-file-buffer file)))
    (when (and buffer (buffer-modified-p buffer))
      (user-error "该文件在 Emacs 中有未保存修改，请先保存")))
  (require 'url-util)
  (require 'json)
  (unless (fboundp 'my/embedded-browser-open) (require 'init-browse))
  (let* ((home (my/office-local-server))
         (base (replace-regexp-in-string "/zh-CN/\\'" "" home))
         (token (my/office-random-token))
         (dir (expand-file-name token (my/office-staging-directory)))
         (filename (file-name-nondirectory file))
         (hash (with-temp-buffer (set-buffer-multibyte nil)
                                 (insert-file-contents-literally file)
                                 (secure-hash 'sha256 (current-buffer)))))
    (make-directory dir nil)
    (set-file-modes dir #o700)
    (condition-case err
        (progn
          (let ((coding-system-for-write 'utf-8-unix))
            (with-temp-file (expand-file-name "manifest.json" dir)
              (insert (json-encode `((path . ,file) (sha256 . ,hash))))))
          (set-file-modes (expand-file-name "manifest.json" dir) #o600)
          (my/office-open-local-browser
           (format "%s/_office-bridge/%s?name=%s" base token
                   (url-hexify-string (encode-coding-string filename 'utf-8)))))
      (error (when (file-directory-p dir) (delete-directory dir t))
             (signal (car err) (cdr err))))))

(defun my/office-find-file-advice (original filename &rest args)
  "在本地 Office 中打开 FILENAME，其他文件调用 ORIGINAL。"
  (if (and (my/office-document-p filename)
           (not (file-directory-p filename))
           (display-graphic-p) (eq system-type 'darwin))
      (my/office-web-open-file (expand-file-name filename))
    (apply original filename args)))

(defun my/office-dired-open-advice (original &rest args)
  "在 Dired 中选择 Office 文件时交给本地网页编辑器。"
  (let ((file (and (derived-mode-p 'dired-mode) (dired-get-file-for-visit))))
    (if (and (my/office-document-p file) (not (file-directory-p file))
             (display-graphic-p) (eq system-type 'darwin))
        (my/office-web-open-file file)
      (apply original args))))

(dolist (command '(find-file find-file-other-window find-file-read-only))
  (unless (advice-member-p #'my/office-find-file-advice command)
    (advice-add command :around #'my/office-find-file-advice)))
(with-eval-after-load 'init-dired
  (dolist (command '(my/dired-open-file my/dired-open-in-new-window dired-find-file))
    (unless (advice-member-p #'my/office-dired-open-advice command)
      (advice-add command :around #'my/office-dired-open-advice))))

(defun my/office-emacs-grid-menu ()
  "打开可选的 Emacs 原生表格功能。"
  (interactive)
  (pcase (completing-read "Emacs 表格：" '("创建或打开表格" "导入 Excel" "导出 Excel") nil t)
    ("创建或打开表格" (call-interactively #'my/office-grid-open))
    ("导入 Excel" (call-interactively #'my/office-excel-open))
    ("导出 Excel" (my/office-excel-export))))

(defun my/office-menu ()
  "打开本地 Office 工作台。"
  (interactive)
  (pcase (completing-read "本地 Office：" '("打开 Office 文件" "新建 Word" "新建 Excel"
                                             "新建 PPT" "Office 主页" "服务管理" "Emacs 表格") nil t)
    ("打开 Office 文件" (call-interactively #'my/office-web-open-file))
    ("新建 Word" (my/office-web-new "docx"))
    ("新建 Excel" (my/office-web-new "xlsx"))
    ("新建 PPT" (my/office-web-new "pptx"))
    ("Office 主页" (my/office-web-open))
    ("服务管理" (my/office-service-menu))
    ("Emacs 表格" (my/office-emacs-grid-menu))))

(global-set-key (kbd "C-c x") #'my/office-menu)
(provide 'init-office)
;;; init-office.el ends here
