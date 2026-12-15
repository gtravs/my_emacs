;;; init-browse.el --- 用 Chrome 打开链接与搜索 -*- lexical-binding: t -*-

;;; Commentary:

;; 把 browse-url 指向 Google Chrome；找不到 Chrome 时回退默认浏览器。
;;   C-c b b  打开 URL
;;   C-c b g  Google 搜索
;;   C-c b u  打开光标处的 URL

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

(use-package browse-url
  :ensure nil
  :config
  (setq browse-url-browser-function #'my/browse-url-with-chrome))

(global-set-key (kbd "C-c b b") #'browse-url)
(global-set-key (kbd "C-c b g") #'my/browse-url-google-search)
(global-set-key (kbd "C-c b u") #'browse-url-at-point)
;; 移除功能重复的旧绑定，并保留用户可能自行配置的其他命令。
(when (eq (lookup-key global-map (kbd "C-c b p")) #'browse-url-at-point)
  (global-unset-key (kbd "C-c b p")))

;; 内嵌搜索：GUI 使用 EGFX；终端使用内置 EWW。
(require 'url-util)
(require 'subr-x)

(defcustom my/embedded-search-url "https://duckduckgo.com/?q=%s"
  "内嵌搜索地址，%s 会替换为经过 URL 编码的关键词。"
  :type 'string :group 'browse-url)

;; 重载时把之前的默认 Google 地址迁移到 DuckDuckGo，保留其他自定义地址。
(when (equal my/embedded-search-url "https://www.google.com/search?q=%s")
  (setq my/embedded-search-url "https://duckduckgo.com/?q=%s"))

(defun my/embedded-browser-open (url)
  "在旁边的窗口打开 URL；图形界面使用 EGFX，终端使用 EWW。"
  (if (and (display-graphic-p) (eq system-type 'darwin) (fboundp 'module-load))
      (progn (require 'egfx-browser) (egfx-browser-open url t))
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

(defun my/embedded-open-local-file (file)
  "在另一窗口用 EGFX 打开本地 FILE；终端使用 EWW。"
  (interactive (list (read-file-name "内嵌打开文件: " nil nil t)))
  (if (and (display-graphic-p) (eq system-type 'darwin) (fboundp 'module-load))
      (progn (require 'egfx-browser) (egfx-browser-open-file file t))
    (require 'eww)
    (let ((window (or (get-buffer-window "*eww*" (selected-frame))
                      (condition-case nil
                          (split-window (selected-window) nil 'right)
                        (error nil)))))
      (unless (window-live-p window) (user-error "窗口太窄，无法在旁边打开 EWW"))
      (select-window window)
      (eww-open-file file))))

(global-set-key (kbd "C-c b o") #'my/embedded-open-local-file)
(global-set-key (kbd "C-c b s") #'my/embedded-search)
(global-set-key (kbd "C-c b w") #'my/embedded-open-url)

;; 浏览器内沿用当前配置的缓冲区循环，而非覆盖为浏览器标签循环。
;; 地址栏不保存访问历史，也不自动恢复上次浏览会话。
;; 原生深色主题优先，避免对浅色网页自动注入动态 CSS；可随时用 G D 恢复。
;; 固定标签宽度避免切换时地址与标题反复重排。
(setq egfx-browser-dark-reader nil
      egfx-browser-tab-style 'fixed
      egfx-browser-auto-save-session nil
      egfx-browser-restore-session-on-startup nil
      egfx-browser-memory-auto-index nil)
(defun my/egfx-skip-history (&rest _args)
  "不记录 EGFX 的地址栏访问历史。"
  nil)
(with-eval-after-load 'egfx-browser-store
  (unless (advice-member-p #'my/egfx-skip-history 'egfx-browser--store-record-visit)
    (advice-add 'egfx-browser--store-record-visit :override #'my/egfx-skip-history)))

;; 旧的网页快照不再作为地址栏建议，输入历史也不再累积。
(defun my/egfx-no-memory-suggestions (_query candidates _table)
  "只返回 CANDIDATES，不在地址栏显示网页记忆。"
  candidates)
(defun my/egfx-no-url-input-history (original &rest args)
  "调用 ORIGINAL 时不保留地址栏输入。"
  (let ((history-add-new-input nil)) (apply original args)))
(with-eval-after-load 'egfx-browser-omnibar
  (setq egfx-browser--url-history nil)
  (unless (advice-member-p #'my/egfx-no-memory-suggestions 'egfx-browser--omnibar-with-memory)
    (advice-add 'egfx-browser--omnibar-with-memory :override #'my/egfx-no-memory-suggestions))
  (unless (advice-member-p #'my/egfx-no-url-input-history 'egfx-browser--omnibar-read)
    (advice-add 'egfx-browser--omnibar-read :around #'my/egfx-no-url-input-history)))

(defun my/egfx-browser-quit-all ()
  "关闭所有浏览器标签、释放视图并收起当前分屏。"
  (interactive)
  (unless (derived-mode-p 'egfx-browser-mode)
    (user-error "请在内嵌浏览器中使用"))
  (let ((window (selected-window)))
    ;; 包含固定标签；浏览器的 kill-buffer-hook 会释放每个原生 WebView。
    (egfx-browser-close-all t)
    (when (egfx-browser--all-buffers)
      (user-error "仍有浏览器标签未关闭，请检查提示后重试"))
    ;; 不将这些标签留在关闭标签恢复列表中。
    (setq egfx-browser--closed-tabs nil)
    (when (fboundp 'egfx-browser-server-disconnect)
      (egfx-browser-server-disconnect))
    (when (and (window-live-p window) (not (one-window-p t)))
      (delete-window window))
    (message "浏览器已关闭")))

(with-eval-after-load 'egfx-browser
  ;; 浏览器标签循环和普通缓冲区循环各用一组键。
  (dolist (key '("<backtab>" "S-<tab>" "<iso-lefttab>"))
    (define-key egfx-browser-mode-map (kbd key) #'egfx-browser-tab-next))
  (define-key egfx-browser-mode-map (kbd "C-<tab>") #'my/cycle-buffer-next)
  (define-key egfx-browser-mode-map (kbd "C-S-<tab>") #'my/cycle-buffer-previous)
  (define-key egfx-browser-mode-map (kbd "C-<iso-lefttab>") #'my/cycle-buffer-previous)
  (define-key egfx-browser-mode-map (kbd "C-q") #'egfx-browser-close)
  (define-key egfx-browser-mode-map (kbd "C-S-q") #'my/egfx-browser-quit-all))

;; EGFX 入口按需加载。
(use-package egfx-browser
  :ensure t
  :commands (egfx-browser-open egfx-browser-open-file))
(use-package egaf-monitor
  :ensure t
  :commands (egaf-monitor))
(global-set-key (kbd "C-c b e") #'egfx-browser-open)
(global-set-key (kbd "C-c b m") #'egaf-monitor)

(provide 'init-browse)
;;; init-browse.el ends here

;; 普通浏览与本机 Office 不因 Mesh 连接而自动切换到远程浏览器会话。
(defun my/egfx-browser-keep-local-on-mesh ()
  "Keep the ordinary browser session local when Mesh changes nodes."
  (when (boundp 'egfx-mesh-remote-changed-hook)
    (remove-hook 'egfx-mesh-remote-changed-hook #'egfx-browser--on-mesh-remote-changed))
  (when (boundp 'egfx-mesh-node-changed-hook)
    (remove-hook 'egfx-mesh-node-changed-hook #'egfx-browser--on-mesh-node-changed))
  ;; Existing remote tabs remain alive.  Only newly opened tabs use local default.
  (when (and (boundp 'egfx-browser--active-session-id)
             (stringp egfx-browser--active-session-id)
             (string-prefix-p "remote:" egfx-browser--active-session-id))
    (setq egfx-browser--active-session-id "default"))
  (when (and (boundp 'egfx-browser-active-profile)
             (stringp egfx-browser-active-profile)
             (string-prefix-p "remote-" egfx-browser-active-profile))
    (setq egfx-browser-active-profile "default")))

(with-eval-after-load 'egfx-browser
  (run-at-time 0 nil #'my/egfx-browser-keep-local-on-mesh))
(with-eval-after-load 'egfx-mesh
  (run-at-time 0 nil #'my/egfx-browser-keep-local-on-mesh))
