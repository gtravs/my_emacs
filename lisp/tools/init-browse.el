;;; init-browse.el --- 用 Chrome 打开链接与搜索 -*- lexical-binding: t -*-

;;; Commentary:

;; 把 browse-url 指向 Google Chrome；找不到 Chrome 时回退默认浏览器。
;;   C-c b b  打开 URL
;;   C-c b g  Google 搜索
;;   C-c b u  打开光标处的 URL
;;   C-c b p  打开光标处 URL（at-point 版本）

;;; Code:

(defun my/has-chrome-p ()
  "检查 Google Chrome 是否已安装。"
  (or (file-exists-p "/Applications/Google Chrome.app")
      (file-exists-p "/Applications/Chrome.app")))

(defun my/browse-url-with-chrome (url &optional _)
  "用 Google Chrome 打开 URL。"
  (if (my/has-chrome-p)
      (progn
        (message "正在用 Google Chrome 打开: %s" url)
        (shell-command (format "open -a \"Google Chrome\" \"%s\"" url)))
    (message "Google Chrome 未找到，使用默认浏览器")
    (browse-url-default-browser url)))

;;;###autoload
(defun my/browse-url-google-search (search-term)
  "用 Google Chrome 搜索 SEARCH-TERM。"
  (interactive "s搜索内容: ")
  (browse-url (concat "https://www.google.com/search?q="
                      (url-hexify-string search-term))))

;;;###autoload
(defun my/browse-url-current-url ()
  "用 Google Chrome 打开当前光标处的 URL。"
  (interactive)
  (browse-url-at-point))

(use-package browse-url
  :ensure nil
  :config
  (setq browse-url-browser-function #'my/browse-url-with-chrome))

(global-set-key (kbd "C-c b b") #'browse-url)
(global-set-key (kbd "C-c b g") #'my/browse-url-google-search)
(global-set-key (kbd "C-c b u") #'my/browse-url-current-url)
(global-set-key (kbd "C-c b p") #'browse-url-at-point)

;; 内嵌搜索：GUI 使用 Appine；终端使用内置 EWW。
(require 'url-util)
(require 'subr-x)

(defcustom my/embedded-search-url "https://duckduckgo.com/?q=%s"
  "内嵌搜索地址，%s 会替换为经过 URL 编码的关键词。"
  :type 'string :group 'browse-url)

;; 重载时把之前的默认 Google 地址迁移到 DuckDuckGo，保留其他自定义地址。
(when (equal my/embedded-search-url "https://www.google.com/search?q=%s")
  (setq my/embedded-search-url "https://duckduckgo.com/?q=%s"))

(defun my/embedded-browser-open (url)
  "在旁边的窗口打开 URL；图形 macOS 使用 Appine，终端使用 EWW。"
  (if (and (display-graphic-p) (eq system-type 'darwin)
           (fboundp 'module-load))
      (let ((directory (expand-file-name "site-lisp/appine" my/emacs-dir)))
        (unless (file-exists-p (expand-file-name "appine.el" directory))
          (user-error "Appine 尚未安装：%s" directory))
        (add-to-list 'load-path directory)
        (require 'appine)
        (setq appine-window-size 0.5)
        (appine-open-url url))
    (require 'eww)
    (let* ((existing (get-buffer-window "*eww*" (selected-frame)))
           (window (or existing
                       (condition-case nil
                           (split-window (selected-window) nil 'right)
                         (error nil)))))
      (unless (window-live-p window)
        (user-error "窗口太窄，无法在旁边打开 EWW"))
      (select-window window)
      (eww url))))

(defun my/embedded-search (query)
  "搜索选中的文字；没有选区时提示输入 QUERY。"
  (interactive
   (list (if (use-region-p)
             (buffer-substring-no-properties (region-beginning) (region-end))
           (read-string "内嵌搜索: "))))
  (when (string-empty-p (string-trim query)) (user-error "搜索内容不能为空"))
  (my/embedded-browser-open
   (format my/embedded-search-url (url-hexify-string query))))

(defun my/embedded-open-url (url)
  "在 Emacs 的浏览器窗口打开 URL。"
  (interactive (list (read-string "内嵌打开网址: " (thing-at-point 'url t))))
  (my/embedded-browser-open url))

(defun my/appine-open-local-file (file)
  "用 Appine 打开本地 FILE。"
  (interactive (list (read-file-name "Appine 打开文件: " nil nil t)))
  (unless (and (display-graphic-p) (eq system-type 'darwin) (fboundp 'module-load))
    (user-error "Appine 需要 macOS 图形版 Emacs"))
  (let ((directory (expand-file-name "site-lisp/appine" my/emacs-dir)))
    (unless (file-exists-p (expand-file-name "appine.el" directory))
      (user-error "Appine 尚未安装：%s" directory))
    (add-to-list 'load-path directory)
    (require 'appine)
    (setq appine-window-size 0.5)
    (appine-open-file file)))

;; 更新旧快捷键时只移除本命令的旧绑定。
(when (eq (lookup-key global-map (kbd "C-c a f")) #'my/appine-open-local-file)
  (global-unset-key (kbd "C-c a f")))
(global-set-key (kbd "C-c b o") #'my/appine-open-local-file)

(global-set-key (kbd "C-c b s") #'my/embedded-search)
(global-set-key (kbd "C-c b w") #'my/embedded-open-url)

;; Appine 的原生网页独立于 Emacs 缓冲区，关闭时需要显式清理。
(defun my/appine-stop-on-buffer-kill ()
  "关闭 Appine 缓冲区时清理原生网页和媒体播放。"
  (when (and (featurep 'appine-module) (fboundp 'appine-native-close))
    (when (fboundp 'appine--set-active) (appine--set-active nil))
    (appine-native-close)))

(defun my/appine-register-cleanup (buffer)
  "给 Appine 的 BUFFER 添加关闭清理，返回 BUFFER。"
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (add-hook 'kill-buffer-hook #'my/appine-stop-on-buffer-kill nil t)))
  buffer)

(defun my/appine-cleanup-deleted-window (original &optional window)
  "删除最后一个 Appine WINDOW 时关闭它的缓冲区。"
  (let* ((window (or window (selected-window)))
         (buffer (and (window-live-p window) (window-buffer window)))
         (appine-buffer (and (boundp 'appine--buffer-name)
                             (get-buffer appine--buffer-name)))
         (result (funcall original window)))
    (when (and (eq buffer appine-buffer) (buffer-live-p buffer)
               (not (get-buffer-window-list buffer nil t)))
      (kill-buffer buffer))
    result))

(with-eval-after-load 'appine
  (advice-add 'appine--buffer :filter-return #'my/appine-register-cleanup)
  (advice-add 'delete-window :around #'my/appine-cleanup-deleted-window)
  (when-let* ((buffer (get-buffer appine--buffer-name)))
    (my/appine-register-cleanup buffer)))

(provide 'init-browse)
;;; init-browse.el ends here
