;;; init-basic.el --- 基础配置设置 -*- lexical-binding: t -*-

;;; Commentary:
;; 这个文件为基本配置
;;; Code:
;; 基础设置
;; macOS 上仅为 Emacs 本机编译指定兼容的最低系统版本，
;; 不改变 shell 中 gcc/clang 的目标版本。
(when (and (eq system-type 'darwin) (>= emacs-major-version 31)
           (fboundp 'native-comp-available-p) (native-comp-available-p))
  (require 'comp)
  (add-to-list 'native-comp-driver-options "-mmacosx-version-min=15.0"))

;; 开启 Repeat Mode，减少连续按键的修饰键 (比如 C-x ^ ^ ^)
(repeat-mode 1)
(setq confirm-kill-emacs #'yes-or-no-p)   ; 在关闭 Emacs 前询问是否确认关闭，防止误触
(electric-pair-mode t)            ; 自动补全括号
(add-hook 'prog-mode-hook #'show-paren-mode) ; 编程模式下，光标在括号上时高亮另一个括号
(column-number-mode t)            ; 在 Mode line 上显示列号
(global-auto-revert-mode t)         ; 当另一程序修改了文件时，让 Emacs 及时刷新 Buffer
(delete-selection-mode t)          ; 选中文本后输入文本会替换文本（更符合我们习惯了的其它编辑器的逻辑）
(setq inhibit-startup-message t)       ; 关闭启动 Emacs 时的欢迎界面
;; 自动保存和版本化备份集中存放，避免污染项目目录。
(let ((backup-dir (expand-file-name "var/backups/" user-emacs-directory))
      (autosave-dir (expand-file-name "var/auto-save/" user-emacs-directory)))
  (make-directory backup-dir t)
  (make-directory autosave-dir t)
  (setq backup-directory-alist `(("." . ,backup-dir))
        auto-save-file-name-transforms `((".*" ,autosave-dir t))
        make-backup-files t
        version-control t
        kept-new-versions 10
        kept-old-versions 2
        delete-old-versions t
        auto-save-default t
        create-lockfiles t))
(add-hook 'prog-mode-hook #'hs-minor-mode)  ; 编程模式下，可以折叠代码块
(global-display-line-numbers-mode 1)     ; 在 Window 显示行号
(tool-bar-mode -1)              ; （熟练后可选）关闭 Tool bar
(when (display-graphic-p) (toggle-scroll-bar -1)) ; 图形界面时关闭滚动条


(setq display-line-numbers-type 'relative)  ; （可选）显示相对行号
(add-to-list 'default-frame-alist '(width . 90)) ; （可选）设定启动图形界面时的初始 Frame 宽度（字符数）
(add-to-list 'default-frame-alist '(height . 55)) ; （可选）设定启动图形界面时的初始 Frame 高度（字符数）
(setq dired-auto-revert-buffer t)
;; 字体
(set-frame-font "Hack Nerd Font-14" nil t)


;; ========== Emacs 基础性能优化 ==========
;; 禁用不必要的界面元素，这些虽不可见但可能消耗资源
(setq inhibit-startup-screen t)    ; 禁用启动画面
(menu-bar-mode -1)                 ; 禁用菜单栏（您可能已设置）
(tool-bar-mode -1)                 ; 禁用工具栏（您可能已设置）
;;(scroll-bar-mode -1)                ; 禁用滚动条（您可能已设置）

;; 垃圾回收优化：提高触发GC的阈值，减少频繁的小规模GC
(setq gc-cons-threshold 80000000)   ; 初始阈值设为80MB
(setq gc-cons-percentage 0.1)       ; GC占用内存比例

;; 在最小缓冲区激活时（如使用 Ivy 时），临时进一步提高 GC 阈值，使输入更流畅
(defun my/minibuffer-setup-hook ()
  (setq gc-cons-threshold 400000000)) ; 临时提升至400MB

(defun my/minibuffer-exit-hook ()
  (setq gc-cons-threshold 80000000)) ; 恢复为80MB

(add-hook 'minibuffer-setup-hook #'my/minibuffer-setup-hook)
(add-hook 'minibuffer-exit-hook #'my/minibuffer-exit-hook)

;; 文件保护
;; 文件锁、备份和自动保存在上方统一配置。




;; 启用 ANSI 颜色显示
(require 'ansi-color)
(defun my-shell-mode-hook ()
  (setq-local ansi-color-faces-vector
              [default bold italic underline bold italic underline bold])
  (add-hook 'comint-output-filter-hook 'ansi-color-process-region))
(add-hook 'shell-mode-hook 'my-shell-mode-hook)


;; HTTP/HTTPS 代理
(setq url-proxy-services
      '(("no_proxy" . "^\\(localhost\\|127\\.0\\.0\\.1\\|10\\..*\\|192\\.168\\..*\\)")
        ("http" . "127.0.0.1:7897")
        ("https" . "127.0.0.1:7897")))

;; 为 package.el 设置
(setq package-archive-proxy
      '(("gnu" . "direct")
        ("melpa" . "direct")
        ("org" . "direct")))

;; 可选：为 git 命令设置代理（用于 straight.el 等）
(setenv "http_proxy" "http://127.0.0.1:7897")
(setenv "https_proxy" "http://127.0.0.1:7897")
(setenv "all_proxy" "socks5://127.0.0.1:7897")  ; Clash 的 SOCKS5 代理端口


;; 快速缩放窗口
;; 启用 repeat-mode（Emacs 28及以上版本）
(repeat-mode 1)

;; 定义重复映射
(defvar my-window-repeat-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "<") 'shrink-window-horizontally)
    (define-key map (kbd ">") 'enlarge-window-horizontally)
    (define-key map (kbd "^") 'enlarge-window)
    (define-key map (kbd "v") 'shrink-window)
    map))

;; 定义可以重复的命令
(defun my-shrink-window-horizontally-repeat ()
  (interactive)
  (shrink-window-horizontally 1)
  (set-transient-map my-window-repeat-map t))

(defun my-enlarge-window-horizontally-repeat ()
  (interactive)
  (enlarge-window-horizontally 1)
  (set-transient-map my-window-repeat-map t))

(defun my-enlarge-window-repeat ()
  (interactive)
  (enlarge-window 1)
  (set-transient-map my-window-repeat-map t))

(defun my-shrink-window-repeat ()
  (interactive)
  (shrink-window 1)
  (set-transient-map my-window-repeat-map t))

;; 重新绑定快捷键
(global-set-key (kbd "C-c <") 'my-shrink-window-horizontally-repeat)
(global-set-key (kbd "C-c >") 'my-enlarge-window-horizontally-repeat)
(global-set-key (kbd "C-c ^") 'my-enlarge-window-repeat)
(global-set-key (kbd "C-c v") 'my-shrink-window-repeat)

(defun my-ultimate-kill-buffer-and-window ()
  "安全关闭当前缓冲区；成功后关闭当前窗口。"
  (interactive)
  (let ((buffer (current-buffer))
        (window (selected-window)))
    ;; `kill-buffer' 自行询问未保存内容和关联进程；取消时保留窗口。
    (when (kill-buffer buffer)
      (when (and (window-live-p window) (not (one-window-p t)))
        (delete-window window)))))

;; 保留原有习惯，也提供不覆盖标准 C-q 的按键。
(global-set-key (kbd "C-q") #'my-ultimate-kill-buffer-and-window)
(global-set-key (kbd "C-c q") #'my-ultimate-kill-buffer-and-window)

;;; M-! 异步 shell 

(defun my/shell-command-async-output (command)
  "执行 Shell 命令，强制输出到缓冲区，支持补全，并优先上下分屏显示。
  此版本使用异步执行，适用于服务器等长时间运行的进程。"
  (interactive
   (list
    (read-shell-command "Shell command: ")))
  
  (let* ((buffer-name (format "*Shell Command: %s*" command)) ; 使用动态 Buffer 名称
         (output-buffer (get-buffer-create buffer-name)))
    
    ;; 1. 启动前设置
    (with-current-buffer output-buffer
      (setq buffer-read-only nil) ; 确保缓冲区可写
      (erase-buffer))
    
    ;; 2. 启动异步进程
    ;; start-process-shell-command: 启动非阻塞 Shell 进程，解决卡死问题
    (start-process-shell-command buffer-name output-buffer command)
    
    ;; 3. 显示缓冲区（强制上下分屏）
    (let ((split-width-threshold nil) ; 禁止自动左右分屏
          (split-height-threshold 0)) ; 只要有高度，就允许上下分屏
      (pop-to-buffer output-buffer))
    
    ;; 4. 通知用户，并切换到该缓冲区
    (message "Started async process: %s" command)
    (select-window (get-buffer-window output-buffer))))

(global-set-key (kbd "M-!") 'my/shell-command-async-output)


;;; eshell setting 
(defvar my-eshell-toggle-buffer nil "记录当前的 eshell buffer。")
(defvar my-eshell-previous-window-config nil "记录切换前窗口配置。")

(defun my-eshell-toggle ()
  "切换显示或隐藏 eshell 缓冲区，并确保光标定位到 Eshell。"
  (interactive)
  (let ((buf (or my-eshell-toggle-buffer (get-buffer "*eshell*"))))
    (if (and buf (get-buffer-window buf 'visible))
        ;; 如果 eshell 缓冲区在当前某个窗口可见，则隐藏它
        (progn
          (quit-window nil (get-buffer-window buf))
          (message "Eshell hidden."))
      ;; 如果 eshell 缓冲区不可见（或不存在），则显示它
      (unless (and buf (buffer-live-p buf))
        ;; 如果缓冲区不存在，则创建新的 eshell 缓冲区
        (setq buf (generate-new-buffer "*eshell*"))
        (with-current-buffer buf
          (eshell-mode))
        (setq my-eshell-toggle-buffer buf))
      
      ;; 显示缓冲区并确保光标定位到 Eshell
      (let ((eshell-window (display-buffer-below-selected buf nil)))
        (select-window eshell-window)  ; 关键修改：切换窗口焦点
        (when (eq (window-buffer eshell-window) buf)
          (with-current-buffer buf
            (goto-char (point-max)))))  ; 光标移动到缓冲区末尾
      (message "Eshell shown."))))

;; 将函数绑定到 C-`
(global-set-key (kbd "C-`") 'my-eshell-toggle)


;; ========== 浏览器配置 ==========
;; 配置 browse-url 使用 Google Chrome
(use-package browse-url
  :ensure nil
  :config
  ;; 检查 Google Chrome 是否可用
  (defun my/has-chrome-p ()
    "检查 Google Chrome 是否已安装"
    (or (file-exists-p "/Applications/Google Chrome.app")
        (file-exists-p "/Applications/Chrome.app")))

  ;; 主函数：使用 Google Chrome 打开 URL
  (defun my/browse-url-with-chrome (url &optional _)
    "用 Google Chrome 打开 URL"
    (if (my/has-chrome-p)
        (progn
          (message "正在用 Google Chrome 打开: %s" url)
          (shell-command (format "open -a \"Google Chrome\" \"%s\"" url)))
      (message "Google Chrome 未找到，使用默认浏览器")
      (browse-url-default-browser url)))

  ;; 设置浏览器函数
  (setq browse-url-browser-function 'my/browse-url-with-chrome))

;; 添加一些方便的功能
(defun my/browse-url-google-search (search-term)
  "用 Google Chrome 搜索指定内容"
  (interactive "s搜索内容: ")
  (browse-url (concat "https://www.google.com/search?q="
                     (url-hexify-string search-term))))

(defun my/browse-url-current-url ()
  "用 Google Chrome 打开当前光标处的 URL 或当前行的 URL"
  (interactive)
  (browse-url-at-point))

;; 绑定快捷键
(global-set-key (kbd "C-c b b") 'browse-url)                ; 打开 URL
(global-set-key (kbd "C-c b g") 'my/browse-url-google-search) ; Google 搜索
(global-set-key (kbd "C-c b u") 'my/browse-url-current-url)   ; 打开当前 URL
(global-set-key (kbd "C-c b p") 'browse-url-at-point)         ; 打开光标处 URL

;; 移除原来的麻烦快捷键（可选）
(global-unset-key (kbd "M-S-@"))
(global-set-key (kbd "C-;") 'mark-word)

;; 绑定字体缩放快捷键
(global-set-key (kbd "C-=") 'text-scale-increase)   ; 放大字体
(global-set-key (kbd "C--") 'text-scale-decrease)    ; 缩小字体

;; CUA 配置
(cua-selection-mode 1) ; 启用CUA的选择模式，包括矩形编辑

;; 检测CUA矩形模式
(defun my-cua-smart-paste ()
  "CUA模式下智能粘贴"
  (interactive)
  ;; 检查是否处于CUA矩形模式
  (if (and cua-mode (cua-rectangle-mark-mode))
      (progn
        ;; 获取剪贴板内容
        (let ((text (if (fboundp 'ns-get-pasteboard)
                        (ns-get-pasteboard)
                      (current-kill 0))))
          ;; 执行矩形插入
          (string-insert-rectangle (region-beginning) (region-end) text)
          ;; 退出矩形模式
          (cua--deactivate-rectangle)))
    ;; 普通粘贴
    (cua-paste)))

;; 重新绑定CUA粘贴快捷键
(define-key cua-global-keymap (kbd "s-v") 'my-cua-smart-paste)

;; C-tab 快速切换
;; 启用ido模式
;;(ido-mode 1)
;; 将C-tab绑定到ido-switch-buffer
;;(global-set-key (kbd "C-<tab>") 'ido-switch-buffer)

(global-set-key (kbd "C-<tab>") 'ivy-switch-buffer)

;; compile 快捷键
(global-set-key (kbd "C-c c") 'compile)

;; 告诉 Emacs 启用系统剪贴板支持
(setq x-select-enable-clipboard t)
;; 将 M-w 重新定义为同时复制到 Emacs 内部环和系统剪贴板

;; 图形界面下，确保剪贴板同步开启
(when (display-graphic-p)
  (setq x-select-enable-clipboard t))

;; 终端模式下，通过 advice 机制增强 M-w 的功能
(defun my/kill-ring-save (orig-fun beg end &optional region)
  (unless (display-graphic-p)
    (let ((inhibit-message t))
      (shell-command-on-region beg end "pbcopy"))) ; 使用 pbcopy
  (funcall orig-fun beg end region))


(advice-add 'kill-ring-save :around #'my/kill-ring-save)


;;; Init-basic.el end
(provide 'init-basic)
