;;; init-launcher.el --- 中文统一启动器 -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'project)
(require 'recentf)
(require 'consult)
(require 'url-util)

(defvar my/launcher-history nil "统一启动器的输入历史。")
(defvar my/launcher-app-cache nil "缓存已发现的 macOS 应用。")
(defvar my/launcher-app-index-process nil "后台应用索引进程。")
(defvar my/launcher-app-index-time 0 "上次更新应用索引的时间。")
(defvar my/launcher-raycast-query nil "准备发送到 Raycast 的搜索词。")
(defvar my/launcher-fast-cache nil "常用目录及文件缓存。")
(defvar my/launcher-fast-cache-time 0 "上次扫描常用目录的时间。")
(defcustom my/launcher-fast-roots
  (mapcar #'expand-file-name '("~/Sec" "~/Documents" "~/Desktop" "~/Downloads"))
  "优先搜索的常用目录。" :type '(repeat directory) :group 'convenience)


(defun my/launcher-app-entry (path)
  "为应用 PATH 创建显示名称和实际路径。"
  (cons (file-name-base path) path))

(defun my/launcher-index-apps ()
  "在后台用 Spotlight 发现其他目录和系统应用。"
  (when (and (eq system-type 'darwin) (file-executable-p "/usr/bin/mdfind")
             (not (and my/launcher-app-index-process
                       (process-live-p my/launcher-app-index-process))))
    (setq my/launcher-app-index-time (float-time))
    ;; 不创建并删除临时缓冲区：全局 minor mode 正在遍历缓冲区时，
    ;; 异步删除缓冲区会导致它尝试选中已删除的缓冲区。
    (let ((output ""))
      (setq my/launcher-app-index-process
            (make-process :name "launcher-app-index" :buffer nil :noquery t
                          :command (list "/usr/bin/mdfind"
                                         "kMDItemContentType == \"com.apple.application-bundle\"")
                          :filter (lambda (_proc chunk) (setq output (concat output chunk)))
                          :sentinel
                          (lambda (proc _event)
                            (when (and (eq (process-status proc) 'exit)
                                       (= (process-exit-status proc) 0))
                              (let ((seen (make-hash-table :test #'equal))
                                    (apps (copy-sequence my/launcher-app-cache)))
                                (dolist (app apps) (puthash (cdr app) t seen))
                                (dolist (path (split-string output "\n" t))
                                  (when (and (string-suffix-p ".app" path)
                                             (not (gethash path seen))
                                             (file-directory-p path))
                                    (puthash path t seen)
                                    (push (my/launcher-app-entry path) apps)))
                                (setq my/launcher-app-cache
                                      (sort apps (lambda (a b) (string-lessp (car a) (car b)))))))))))))

(defun my/launcher-apps ()
  "列出常见应用目录的应用，不深入扫描应用包。"
  (or my/launcher-app-cache
      (setq my/launcher-app-cache
            (let (apps)
              (dolist (dir (list "/Applications" "/System/Applications"
                                 "/System/Applications/Utilities"
                                 "/System/Library/CoreServices"
                                 (expand-file-name "~/Applications")))
                (when (file-directory-p dir)
                  (dolist (path (directory-files dir t "\\.app\\'" t))
                    (when (file-directory-p path)
                      (push (my/launcher-app-entry path) apps)))))
              (sort apps (lambda (a b) (string-lessp (car a) (car b))))))))

(defvar my/launcher-app-localized-cache (make-hash-table :test #'equal)
  "缓存应用包的中文显示名称。")

(defun my/launcher-app-localized-name (path)
  "读取应用 PATH 的简体中文显示名称；未提供时返回 nil。"
  (let ((cached (gethash path my/launcher-app-localized-cache 'not-cached)))
    (if (not (eq cached 'not-cached)) cached
      (let ((name
             (catch 'found
               (dolist (locale '("zh-Hans" "zh_CN" "zh-Hans-CN" "zh-CN"))
                 (let ((file (expand-file-name
                              (concat "Contents/Resources/" locale ".lproj/InfoPlist.strings") path)))
                   (when (file-readable-p file)
                     (condition-case nil
                         (with-temp-buffer
                           (insert-file-contents file)
                           (goto-char (point-min))
                           (when (re-search-forward
                                  "\"CFBundle\\(?:DisplayName\\|Name\\)\"[[:space:]]*=[[:space:]]*\"\\([^\"]+\\)\""
                                  nil t)
                             (throw 'found (match-string-no-properties 1)))
                           (goto-char (point-min))
                           (when (re-search-forward
                                  "<key>CFBundle\\(?:DisplayName\\|Name\\)</key>[[:space:]]*<string>\\([^<]+\\)</string>"
                                  nil t)
                             (throw 'found (match-string-no-properties 1))))
                       (error nil))))))))
        (puthash path name my/launcher-app-localized-cache)
        name))))

(defun my/launcher-app-items ()
  "使用应用中文显示名及包名；同名应用附上所在目录。"
  (let* ((apps (my/launcher-apps))
         (named (mapcar (lambda (item)
                          (let* ((base (car item)) (path (cdr item))
                                 (local (my/launcher-app-localized-name path)))
                            (cons (if (and (stringp local) (not (string-empty-p local))
                                           (not (string-equal (downcase local) (downcase base))))
                                      (format "%s · %s" local base)
                                    base)
                                  path)))
                        apps))
         (counts (make-hash-table :test #'equal)))
    (dolist (item named) (puthash (car item) (1+ (gethash (car item) counts 0)) counts))
    (mapcar (lambda (item)
              (if (> (gethash (car item) counts) 1)
                  (cons (format "%s · %s" (car item)
                                (abbreviate-file-name (file-name-directory (cdr item))))
                        (cdr item))
                item))
            named)))

(defun my/launcher-refresh-apps ()
  "清除应用缓存，以便下次搜索时发现新安装的应用。"
  (interactive)
  (setq my/launcher-app-cache nil my/launcher-app-index-time 0)
  (clrhash my/launcher-app-localized-cache)
  (my/launcher-apps)
  (my/launcher-index-apps)
  (message "正在后台更新应用列表"))

(defun my/launcher-buffers ()
  "返回可供切换的缓冲区。"
  (mapcar (lambda (buffer) (cons (buffer-name buffer) buffer))
          (seq-filter (lambda (buffer)
                        (not (string-prefix-p " " (buffer-name buffer))))
                      (buffer-list))))

(defun my/launcher-projects ()
  "列出已知且仍存在的本地项目。"
  (let* ((current (ignore-errors (project-current nil)))
         (current-root (or (and current (project-root current))
                           (and (not (file-remote-p default-directory))
                                (locate-dominating-file default-directory "Makefile"))))
         (roots (delete-dups (append (when current-root (list current-root))
                                     (project-known-project-roots)))))
    (mapcar (lambda (dir) (cons (abbreviate-file-name dir) dir))
            (seq-filter (lambda (dir) (or (file-remote-p dir) (file-directory-p dir)))
                        roots))))

(defun my/launcher-commands ()
  "列出可交互的 Emacs 命令。"
  (all-completions "" obarray #'commandp))

(defun my/launcher-fast-paths ()
  "快速列出常用目录内两层文件，优先显示目录。"
  (when (> (- (float-time) my/launcher-fast-cache-time) 120)
    (setq my/launcher-fast-cache-time (float-time))
    (let (dirs files)
      (dolist (root my/launcher-fast-roots)
        (when (and (not (file-remote-p root)) (file-directory-p root))
          (push root dirs)
          (dolist (path (directory-files root t directory-files-no-dot-files-regexp t))
            (unless (string-prefix-p "." (file-name-nondirectory path))
              (if (file-directory-p path)
                  (progn
                    (push path dirs)
                    (unless (or (file-symlink-p path) (string-suffix-p ".app" path))
                      (dolist (child (directory-files path t directory-files-no-dot-files-regexp t))
                        (unless (string-prefix-p "." (file-name-nondirectory child))
                          (if (file-directory-p child) (push child dirs) (push child files))))))
                (push path files))))))
      (setq my/launcher-fast-cache (append (nreverse dirs) (nreverse files)))))
  my/launcher-fast-cache)

(defun my/launcher-build-file-search (root input)
  "搜索 ROOT 里匹配 INPUT 的文件，优先精确名称和用户目录。"
  (let ((helper (expand-file-name "scripts/launcher-search.py" user-emacs-directory)))
    (when (and (eq system-type 'darwin) (file-executable-p "/usr/bin/mdfind")
               (file-readable-p helper) (>= (length (string-trim input)) 2))
      (cons (list "/usr/bin/python3" helper root (string-trim input))
            (cdr (consult--compile-regexp input 'emacs completion-ignore-case))))))

(defun my/launcher-file-builder (input)
  "为 Spotlight 的 INPUT 创建异步命令。"
  (my/launcher-build-file-search "/" input))

(defun my/launcher-search-directory (directory)
  "仅在 DIRECTORY 中搜索文件名，再选择分屏打开。"
  (interactive (list (read-directory-name "搜索目录：" default-directory nil t)))
  (when (file-remote-p directory) (user-error "当前目录搜索仅支持本机目录"))
  (let* ((consult-async-split-style 'none)
         (path (consult--find "搜索文件或目录："
                              (lambda (input) (my/launcher-build-file-search directory input)) nil)))
    (when path (my/launcher-open-location path 'file))))

(defun my/launcher-grep-directory (directory)
  "使用 ripgrep 在 DIRECTORY 搜索文件内容。"
  (interactive (list (read-directory-name "搜索内容的目录：" default-directory nil t)))
  (when (file-remote-p directory) (user-error "当前内容搜索仅支持本机目录"))
  (let* ((rg (or (executable-find "rg")
                 (and (boundp 'my/ripgrep-fallback-paths)
                      (seq-find #'file-executable-p
                                (mapcar #'expand-file-name my/ripgrep-fallback-paths)))))
         (bin (and rg (file-name-directory rg))))
    (unless rg (user-error "找不到 ripgrep (rg)"))
    (let ((exec-path (cons bin exec-path))
          (process-environment (copy-sequence process-environment)))
      (setenv "PATH" (concat bin path-separator (or (getenv "PATH") "")))
      (consult-ripgrep directory))))

(defun my/launcher-raycast-search (query)
  "打开 Raycast 文件搜索并填入 QUERY。"
  (interactive (list (read-string "Raycast 文件搜索：")))
  (unless (file-directory-p "/Applications/Raycast.app")
    (user-error "没有找到 /Applications/Raycast.app"))
  (let ((url (concat "raycast://extensions/raycast/file-search/search-files?fallbackText="
                     (url-hexify-string (encode-coding-string query 'utf-8)))))
    (let ((proc (start-process "launcher-raycast" nil "/usr/bin/open" url)))
      (set-process-query-on-exit-flag proc nil))))

(defun my/launcher-send-to-raycast ()
  "将当前启动器搜索词转交 Raycast。"
  (interactive)
  (setq my/launcher-raycast-query (minibuffer-contents-no-properties))
  (abort-recursive-edit))

(defvar my/launcher-minibuffer-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-r") #'my/launcher-send-to-raycast)
    map)
  "统一启动器的补全快捷键。")

(defun my/launcher-open-app (path)
  "启动或切换到应用 PATH。"
  (unless (file-directory-p path) (user-error "应用不存在：%s" path))
  (let* ((output (generate-new-buffer " *launcher-open*"))
         (proc (make-process :name "emacs-launch-app" :buffer output :noquery t
                             :command (list "/usr/bin/open" "-a" path)
                             :sentinel
                             (lambda (process _event)
                               (when (memq (process-status process) '(exit signal))
                                 (unwind-protect
                                     (unless (zerop (process-exit-status process))
                                       (message "无法打开应用：%s" path))
                                   (when (buffer-live-p (process-buffer process))
                                     (kill-buffer (process-buffer process)))))))))
    proc))

(defun my/launcher-app-action (path)
  "选择启动应用 PATH、查看所在目录或查看应用包。"
  (let ((choice (read-char-choice
                 "应用操作：RET/o 打开  d 所在目录  b 应用包内容  q 取消："
                 '(?\r ?o ?d ?b ?q))))
    (pcase choice
      ((or ?\r ?o) (my/launcher-open-app path))
      (?d (my/launcher-open-location (file-name-directory (directory-file-name path)) 'file))
      (?b (my/launcher-open-location (file-name-as-directory path) 'file)))))

(defun my/launcher-open-location (value kind)
  "按 KIND 在选定分屏打开 VALUE。"
  (unless (fboundp 'my/open-selected-in-split)
    (user-error "分屏功能尚未加载"))
  (my/open-selected-in-split value kind))

(defun my/launcher-suffix-dispatch (component _index _total)
  "让独立的文件后缀 COMPONENT 精确匹配名称末尾。"
  (when (string-match "\\`\\*?\\(\\.[[:alnum:]_+-]+\\(?:\\.[[:alnum:]_+-]+\\)*\\)\\'" component)
    (cons 'orderless-regexp (concat (regexp-quote (match-string 1 component)) "$"))))

(defun my/launcher ()
  "搜索应用、文件、项目、缓冲区和 Emacs 命令。"
  (interactive)
  (my/launcher-apps)
  (my/launcher-fast-paths)
  (when (> (- (float-time) my/launcher-app-index-time) 300)
    (my/launcher-index-apps))
  (let* ((consult-async-split-style 'none)
         (orderless-style-dispatchers
          (cons #'my/launcher-suffix-dispatch orderless-style-dispatchers))
         (sources
          (list
           (list :name "帮助" :narrow ?h :category 'command
                 :items (lambda () '("快捷键手册" "搜索快捷键" "中文内置命令" "所有快捷键" "搜索命令" "远程文件 SSH" "远程终端 SSH" "表格工作台" "网页 Office"))
                 :kind 'help)
           (list :name "常用位置" :narrow ?d :category 'file
                 :items #'my/launcher-fast-paths :kind 'file)
           (list :name "应用" :narrow ?a :category 'application
                 :items #'my/launcher-app-items :kind 'app)
           (list :name "缓冲区" :narrow ?b :category 'buffer
                 :items #'my/launcher-buffers :kind 'buffer)
           (list :name "项目" :narrow ?p :category 'file
                 :items #'my/launcher-projects :kind 'project)
           (list :name "最近文件" :narrow ?r :category 'file
                 :items (lambda () (seq-filter (lambda (file) (and (not (file-remote-p file)) (file-exists-p file))) recentf-list)) :kind 'file)
           (list :name "命令" :narrow ?c :category 'command
                 :items #'my/launcher-commands :kind 'command)
           (when (and (eq system-type 'darwin) (file-executable-p "/usr/bin/mdfind"))
             (list :name "本机文件" :narrow ?f :category 'file :kind 'file
                   :async (consult--process-collection #'my/launcher-file-builder
                            :min-input 2 :debounce 0.3
                            :highlight (lambda (input) (consult--compile-regexp input 'emacs completion-ignore-case)))))))
         (my/launcher-raycast-query nil)
         (result (condition-case err
                     (consult--multi sources :prompt "启动器（C-c C-r 转 Raycast）：" :require-match t
                                     :keymap my/launcher-minibuffer-map
                                     :history 'my/launcher-history :sort nil)
                   (quit (unless my/launcher-raycast-query (signal (car err) (cdr err))))))
         (value (car-safe result))
         (kind (plist-get (cdr-safe result) :kind)))
    (when my/launcher-raycast-query
      (my/launcher-raycast-search my/launcher-raycast-query))
    (when value
      (pcase kind
        ('help (pcase value
                 ("快捷键手册" (my/key-guide-open))
                 ("搜索快捷键" (my/key-guide-search))
                 ("中文内置命令" (my/command-zh-search))
                 ("所有快捷键" (my/key-guide-all-bindings))
                 ("搜索命令" (my/key-guide-all-commands))
                 ("远程文件 SSH" (my/ssh-remote-files))
                 ("远程终端 SSH" (my/ssh-remote-terminal))
                 ("表格工作台" (my/office-menu))
                 ("网页 Office" (my/office-web-open))))
        ('app (my/launcher-app-action value))
        ('buffer (my/launcher-open-location value 'buffer))
        ((or 'file 'project) (my/launcher-open-location value 'file))
        ('command (call-interactively (intern value)))))))

;; 保留原来的分类工作入口，并将 C-c SPC 升级为统一搜索。
(my/launcher-apps)
(if after-init-time
    (my/launcher-index-apps)
  (add-hook 'emacs-startup-hook #'my/launcher-index-apps))
(global-set-key (kbd "C-c h W") #'my/workflow)
(global-set-key (kbd "C-c SPC") #'my/launcher)
(global-set-key (kbd "C-c s d") #'my/launcher-search-directory)
(global-set-key (kbd "C-c s g") #'my/launcher-grep-directory)
(global-set-key (kbd "C-c s r") #'my/launcher-raycast-search)
(with-eval-after-load 'init-bear
  (define-key my/bear-mode-map (kbd "/") #'my/launcher))

(provide 'init-launcher)
;;; init-launcher.el ends here
