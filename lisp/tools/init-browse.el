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

(defcustom my/embedded-search-engine 'duckduckgo
  "内嵌搜索默认使用的搜索引擎。"
  :type '(choice (const duckduckgo) (const google) (const bing) (const baidu))
  :group 'browse-url)
(defcustom my/embedded-search-timeout 12
  "搜索页面加载超过此秒数时尝试下一个引擎。"
  :type 'integer :group 'browse-url)
(defcustom my/embedded-search-engines
  '((duckduckgo . "https://duckduckgo.com/?q=%s")
    (google . "https://www.google.com/search?q=%s")
    (bing . "https://www.bing.com/search?q=%s")
    (baidu . "https://www.baidu.com/s?wd=%s"))
  "可选搜索引擎；顺序也用于超时后的回退。"
  :type '(alist :key-type symbol :value-type string) :group 'browse-url)
(defvar-local my/embedded-search--pending nil)
(defvar-local my/embedded-search--timer nil)
(defun my/embedded-search--clear ()
  (when (timerp my/embedded-search--timer) (cancel-timer my/embedded-search--timer))
  (setq my/embedded-search--timer nil my/embedded-search--pending nil))
(defun my/embedded-search--same-origin-p (url expected)
  (and (stringp url) (stringp expected)
       (equal (url-host (url-generic-parse-url url))
              (url-host (url-generic-parse-url expected)))))
(defun my/embedded-search--fallback (buffer expected)
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (when (and my/embedded-search--pending
                 (equal expected (plist-get my/embedded-search--pending :url))
                 (my/embedded-search--same-origin-p egfx-browser--url expected))
        (when (timerp my/embedded-search--timer) (cancel-timer my/embedded-search--timer))
        (let ((remaining (plist-get my/embedded-search--pending :remaining))
              (query (plist-get my/embedded-search--pending :query)))
          (if (null remaining)
              (progn (my/embedded-search--clear) (message "搜索超时，所有备用引擎均已尝试"))
            (let* ((engine (car remaining))
                   (url (format (cdr (assq engine my/embedded-search-engines)) query)))
              (setq my/embedded-search--pending (list :url url :query query :remaining (cdr remaining)))
              (message "搜索超时，正在切换到 %s" engine)
              (egfx-browser-goto url)
              (setq my/embedded-search--timer
                    (run-at-time my/embedded-search-timeout nil #'my/embedded-search--fallback buffer url)))))))))
(defun my/embedded-search--event (buffer ev)
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (when my/embedded-search--pending
        (let ((url (plist-get ev :url)) (expected (plist-get my/embedded-search--pending :url)))
          (pcase (plist-get ev :type)
            ('nav-changed
             (when (and (stringp url) (not (string-empty-p url)) (not (equal url "about:blank")))
               (cond ((not (my/embedded-search--same-origin-p url expected)) (my/embedded-search--clear))
                     ((plist-get ev :loading) (plist-put my/embedded-search--pending :started t))
                     ((plist-get my/embedded-search--pending :started) (my/embedded-search--clear)))))
            ('load-error
             (when (my/embedded-search--same-origin-p (or url egfx-browser--url) expected)
               (if (or (equal (plist-get ev :code) -1001)
                       (or (string-match-p "timed? ?out" (downcase (or (plist-get ev :message) "")))
                           (string-match-p "超时" (or (plist-get ev :message) ""))))
                   (run-at-time 0 nil #'my/embedded-search--fallback buffer expected)
                 (my/embedded-search--clear))))))))))
(with-eval-after-load 'egfx-browser-app
  (unless (advice-member-p #'my/embedded-search--event 'egfx-browser--handle-native-event)
    (advice-add 'egfx-browser--handle-native-event :after #'my/embedded-search--event)))
(defun my/embedded-search-select-engine (engine)
  "选择后续内嵌搜索使用的 ENGINE。"
  (interactive (list (intern (completing-read "搜索引擎: " (mapcar (lambda (x) (symbol-name (car x))) my/embedded-search-engines) nil t))))
  (setq my/embedded-search-engine engine)
  (customize-save-variable 'my/embedded-search-engine engine)
  (message "内嵌搜索引擎：%s" engine))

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

(defvar my/embedded-search--choice nil)
(defvar my/embedded-search--picker-map
  (let ((map (make-sparse-keymap)))
    (define-key map [mouse-1] #'my/embedded-search--pick-click)
    map))
(defun my/embedded-search--picker-refresh ()
  (let ((inhibit-read-only t) (pos (point-min)) (end (minibuffer-prompt-end)))
    (while (< pos end)
      (let ((engine (get-text-property pos 'search-engine))
            (next (next-single-property-change pos 'search-engine nil end)))
        (when engine (put-text-property pos next 'face
                                        (if (eq engine my/embedded-search--choice)
                                            'highlight 'minibuffer-prompt)))
        (setq pos next)))))
(defun my/embedded-search--pick-click (event)
  "用鼠标选择本次搜索引擎。"
  (interactive "e")
  (let* ((position (event-start event)) (window (posn-window position))
         (point (posn-point position)))
    (when (and (window-live-p window) (integer-or-marker-p point))
      (with-current-buffer (window-buffer window)
        (when-let* ((engine (get-text-property point 'search-engine)))
          (setq my/embedded-search--choice engine)
          (my/embedded-search--picker-refresh))))))
(defun my/embedded-search--pick-next ()
  "循环选择本次搜索引擎。"
  (interactive)
  (let* ((engines (mapcar #'car my/embedded-search-engines))
         (tail (memq my/embedded-search--choice engines)))
    (setq my/embedded-search--choice (or (cadr tail) (car engines)))
    (my/embedded-search--picker-refresh)))
(defun my/embedded-search--read (initial)
  "显示引擎选择栏并读取搜索词 INITIAL。"
  (let* ((my/embedded-search--choice my/embedded-search-engine)
         (map (make-composed-keymap (let ((keys (make-sparse-keymap)))
                                      (define-key keys (kbd "C-<right>") #'my/embedded-search--pick-next)
                                      (define-key keys (kbd "M-<right>") #'my/embedded-search--pick-next)
                                      keys)
                                    minibuffer-local-map))
         (bar (mapconcat
               (lambda (entry)
                 (let* ((engine (car entry))
                        (label (or (cdr (assq engine '((duckduckgo . "DuckDuckGo") (google . "Google") (bing . "Bing") (baidu . "百度"))))
                                   (symbol-name engine))))
                   (propertize (format " %s " label) 'search-engine engine
                               'face (if (eq engine my/embedded-search--choice) 'highlight 'minibuffer-prompt)
                               'mouse-face 'highlight 'help-echo "点击选择搜索引擎"
                               'keymap my/embedded-search--picker-map)))
               my/embedded-search-engines "  "))
         (prompt (concat bar "  （点击或 C-→ 切换）\n搜索："))
         (query (read-from-minibuffer prompt initial map)))
    (list query my/embedded-search--choice)))

(defun my/embedded-search (query &optional engine)
  "搜索 QUERY，ENGINE 为本次选择的搜索引擎。"
  (interactive
   (my/embedded-search--read
    (when (use-region-p) (buffer-substring-no-properties (region-beginning) (region-end)))) )
  (when (string-empty-p (string-trim query)) (user-error "搜索内容不能为空"))
  (let* ((engine (or engine my/embedded-search-engine))
         (template (cdr (assq engine my/embedded-search-engines)))
         (encoded (url-hexify-string query)))
    (unless template (user-error "未知搜索引擎：%s" engine))
    (let* ((url (format template encoded)) (buffer (my/embedded-browser-open url)))
      (when (and (buffer-live-p buffer) (with-current-buffer buffer (derived-mode-p 'egfx-browser-mode)))
        (with-current-buffer buffer
          (my/embedded-search--clear)
          (setq my/embedded-search--pending
                (list :url url :query encoded :remaining (delq engine (mapcar #'car my/embedded-search-engines))))
          (setq my/embedded-search--timer
                (run-at-time my/embedded-search-timeout nil #'my/embedded-search--fallback buffer url))
          (add-hook 'kill-buffer-hook #'my/embedded-search--clear nil t))))))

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
(defun my/egfx-filter-omnibar-candidates (result)
  "隐藏书签、历史和远程端口建议，只保留标签和搜索入口。"
  (let ((table (cdr result)))
    (cons (cl-remove-if (lambda (candidate)
                          (memq (plist-get (gethash candidate table) :kind)
                                '(bookmark history remote-port)))
                        (car result))
          table)))
(defun my/egfx-no-url-input-history (original &rest args)
  "调用 ORIGINAL 时不保留地址栏输入。"
  (let ((history-add-new-input nil)) (apply original args)))
(defun my/egfx-edit-url-without-history ()
  "编辑当前地址，但不保存输入历史。"
  (interactive)
  (egfx-browser--ensure-buffer)
  (let* ((egfx-browser--editing-url (current-buffer))
         (history-add-new-input nil)
         (next (read-string "URL: " egfx-browser--url)))
    (unless (string-empty-p (string-trim next))
      (egfx-browser-goto next))))
(with-eval-after-load 'egfx-browser-app
  (unless (advice-member-p #'my/egfx-edit-url-without-history 'egfx-browser-edit-url)
    (advice-add 'egfx-browser-edit-url :override #'my/egfx-edit-url-without-history)))
(with-eval-after-load 'egfx-browser-omnibar
  (setq egfx-browser--url-history nil)
  (unless (advice-member-p #'my/egfx-filter-omnibar-candidates 'egfx-browser--omnibar-candidates)
    (advice-add 'egfx-browser--omnibar-candidates :filter-return #'my/egfx-filter-omnibar-candidates))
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
    (when (fboundp 'my/browser-sidebar--teardown)
      (my/browser-sidebar--teardown))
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
;; C-c b e：打开 EGFX 浏览器；OmniBar 不显示书签和历史，书签仍可从 B 或侧边栏访问。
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

;;; 当前网站分流
(defvar my/egfx-site-routing-map
  (let ((map (make-sparse-keymap)))
    (define-key map [header-line mouse-1] #'my/egfx-site-routing-click)
    (define-key map [mouse-1] #'my/egfx-site-routing-click)
    map))
(defun my/egfx-site-routing-header (header)
  "在浏览器工具栏提供当前网站分流入口。"
  (if (and (stringp header) egfx-browser--show-header-line)
      (concat (propertize " ⇄ " 'face 'header-line-highlight
                          'mouse-face 'highlight 'help-echo "设置当前网站直连或使用节点组"
                          'local-map my/egfx-site-routing-map) header)
    header))
(defun my/egfx-site-routing-click (event)
  (interactive "e")
  (let ((window (posn-window (event-start event))))
    (unless (window-live-p window) (user-error "无法确定浏览器窗口"))
    (with-selected-window window (my/egfx-site-routing))))
(defun my/egfx-site-routing ()
  "从当前网页打开网站规则编辑。"
  (interactive)
  (unless (and (boundp 'egfx-browser--url) (stringp egfx-browser--url)) (user-error "当前没有网页"))
  (let* ((url (url-generic-parse-url egfx-browser--url)) (host (url-host url)))
    (unless (and (member (url-type url) '("http" "https")) (stringp host) (not (string-empty-p host)))
      (user-error "请先打开 HTTP 或 HTTPS 网站"))
    (unless (require 'init-proxy-control nil t) (user-error "Clash 代理控制不可用"))
    (my/proxy-custom-edit host)))
(with-eval-after-load 'egfx-browser-app
  (unless (advice-member-p #'my/egfx-site-routing-header 'egfx-browser--header-line)
    (advice-add 'egfx-browser--header-line :filter-return #'my/egfx-site-routing-header)))
