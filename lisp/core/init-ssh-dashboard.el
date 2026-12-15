;;; init-ssh-dashboard.el --- SSH 工作台 -*- lexical-binding: t; -*-
(require 'cl-lib)
(require 'button)
(require 'init-shell)

(defvar my/ssh-dashboard-buffer "*SSH 工作台*")
(defvar-local my/ssh-dashboard-selected-host nil)

(defface my/ssh-dashboard-title '((t :inherit font-lock-keyword-face :height 1.35 :weight bold)) "SSH 工作台标题。")
(defface my/ssh-dashboard-muted '((t :inherit shadow)) "SSH 工作台次要文字。")
(defface my/ssh-dashboard-active '((t :inherit success :weight bold)) "活动状态。")
(defface my/ssh-dashboard-selection '((t :inherit highlight :weight bold)) "当前服务器。")

(defun my/ssh-dashboard-sessions (host)
  "Return running Ghostel buffers whose remote identity matches HOST."
  (cl-remove-if-not
   (lambda (buffer)
     (with-current-buffer buffer
       (let* ((dir default-directory)
              (user (file-remote-p dir 'user))
              (name (file-remote-p dir 'host))
              (identity (and name (concat (if user (concat user "@") "") name))))
         (and identity (equal identity host)))))
   (mapcar #'cdr (my/ssh-active-terminals))))

(defun my/ssh-dashboard-directory ()
  "Return the current host's TRAMP directory."
  (unless my/ssh-dashboard-selected-host (user-error "请先选择或添加服务器"))
  (format "/ssh:%s:~/" my/ssh-dashboard-selected-host))

(defun my/ssh-dashboard-button (text command &optional help)
  "Insert button TEXT for COMMAND with optional HELP."
  (insert-text-button text 'follow-link t 'help-echo help 'action (lambda (_button) (funcall command))
                      'face 'link))

(defun my/ssh-dashboard-render ()
  "Refresh the dashboard without connecting to remote hosts."
  (interactive)
  (let ((inhibit-read-only t)
        (hosts (my/ssh-config-hosts))
        (selected my/ssh-dashboard-selected-host))
    (unless (member selected hosts) (setq selected (car hosts)))
    (setq my/ssh-dashboard-selected-host selected)
    (erase-buffer)
    (insert (propertize "远程工作台" 'face 'my/ssh-dashboard-title) "\n")
    (insert (propertize "SSH  ·  终端  ·  文件  ·  传输" 'face 'my/ssh-dashboard-muted) "\n\n")
    (insert (propertize "服务器" 'face 'bold) "  ")
    (my/ssh-dashboard-button "+ 添加" #'my/ssh-dashboard-add "输入服务器地址并连接")
    (insert "    ")
    (my/ssh-dashboard-button "刷新" #'my/ssh-dashboard-render "刷新列表和终端状态")
    (insert "\n\n")
    (if (null hosts)
        (insert (propertize "  还没有服务器。按 a 添加，或在 ~/.ssh/config 中配置主机。\n" 'face 'my/ssh-dashboard-muted))
      (dolist (host hosts)
        (let* ((current (equal host selected)) (sessions (my/ssh-dashboard-sessions host))
               (name host))
          (insert (if current "  ▸ " "    "))
          (insert-text-button name 'follow-link t
             'face (if current 'my/ssh-dashboard-selection 'link)
             'help-echo "选择服务器" 'action (lambda (_button) (my/ssh-dashboard-select name)))
          (insert "    ")
          (insert (propertize (if sessions (format "● %d 个活动终端" (length sessions)) "○ 未发现活动终端")
                              'face (if sessions 'my/ssh-dashboard-active 'my/ssh-dashboard-muted)))
          (insert "\n"))))
    (insert "\n" (propertize "当前服务器" 'face 'bold) "\n\n  ")
    (insert (propertize (or selected "请先添加服务器") 'face (if selected 'my/ssh-dashboard-selection 'my/ssh-dashboard-muted)))
    (insert "\n\n  ")
    (my/ssh-dashboard-button "打开终端" #'my/ssh-dashboard-terminal "新建 Ghostel 远程终端")
    (insert "      ")
    (my/ssh-dashboard-button "浏览文件" #'my/ssh-dashboard-files "打开远程 Dired")
    (insert "      ")
    (my/ssh-dashboard-button "活动终端" #'my/ssh-dashboard-sessions-menu "切换到此主机的活动终端")
    (insert "\n\n  ")
    (my/ssh-dashboard-button "上传文件" #'my/ssh-dashboard-upload)
    (insert "      ")
    (my/ssh-dashboard-button "下载文件" #'my/ssh-dashboard-download)
    (insert "      ")
    (my/ssh-dashboard-button "管理连接" #'my/ssh-manage)
    (insert "\n\n  ")
    (my/ssh-dashboard-button "Mesh 增强" #'my/ssh-dashboard-mesh-menu "持久终端、远程搜索与端口转发")
    (insert "\n\n" (propertize "m Mesh  ·  a 添加  ·  s 选择  ·  t 终端  ·  f 文件  ·  u 上传  ·  d 下载  ·  g 刷新  ·  q 返回" 'face 'my/ssh-dashboard-muted) "\n")
    (goto-char (point-min))))

(defun my/ssh-dashboard-select (host)
  "Select HOST without initiating a connection."
  (setq my/ssh-dashboard-selected-host host)
  (my/ssh-dashboard-render))

(defun my/ssh-dashboard-choose ()
  "Select a saved host."
  (interactive)
  (let ((hosts (my/ssh-config-hosts)))
    (unless hosts (user-error "没有已保存的服务器，请按 a 添加"))
    (my/ssh-dashboard-select (completing-read "选择服务器：" hosts nil t))))

(defun my/ssh-dashboard-add ()
  "Select or enter a server, save it, and open its terminal."
  (interactive)
  (let* ((dir (my/ssh-read-directory t))
         (user (file-remote-p dir 'user)) (host (file-remote-p dir 'host))
         (identity (concat (if user (concat user "@") "") host)))
    (setq my/ssh-dashboard-selected-host identity)
    (my/ssh-dashboard-render)
    (let ((default-directory dir)) (my/ssh-remote-terminal))))

(defun my/ssh-dashboard-terminal ()
  "Open a Ghostel terminal for the selected host."
  (interactive)
  (let ((default-directory (my/ssh-dashboard-directory)))
    (my/ssh-remember-host my/ssh-dashboard-selected-host)
    (my/ssh-remote-terminal)))

(defun my/ssh-dashboard-files ()
  "Browse the selected host using Dired and TRAMP."
  (interactive)
  (let ((default-directory (my/ssh-dashboard-directory))) (my/ssh-remote-files)))

(defun my/ssh-dashboard-sessions-menu ()
  "Choose an active Ghostel terminal for the selected host."
  (interactive)
  (my/ssh-dashboard-directory)
  (let ((sessions (my/ssh-dashboard-sessions my/ssh-dashboard-selected-host)))
    (unless sessions (user-error "该服务器没有活动终端"))
    (let* ((names (mapcar #'buffer-name sessions))
           (choice (completing-read "切换终端：" names nil t)))
      (pop-to-buffer (get-buffer choice)))))

(defun my/ssh-dashboard-upload ()
  "Upload one local file to the selected host."
  (interactive)
  (let* ((remote (my/ssh-dashboard-directory))
         (default-directory (expand-file-name "~/"))
         (source (read-file-name "上传本地文件：" default-directory nil t))
         (remote-dir (read-directory-name "上传到远程目录：" remote nil t)))
    (when (file-remote-p source) (user-error "请选择本地文件"))
    (unless (file-remote-p remote-dir) (user-error "请选择远程目录"))
    (my/ssh-copy-file source (expand-file-name (file-name-nondirectory source) remote-dir))))

(defun my/ssh-dashboard-download ()
  "Download one file from the selected host."
  (interactive)
  (let* ((remote (my/ssh-dashboard-directory))
         (source (read-file-name "下载远程文件：" remote nil t))
         (default-directory (expand-file-name "~/"))
         (local-dir (read-directory-name "保存到本地目录：" default-directory nil t)))
    (unless (file-remote-p source) (user-error "请选择远程文件"))
    (when (file-remote-p local-dir) (user-error "请选择本地目录"))
    (my/ssh-copy-file source (expand-file-name (file-name-nondirectory source) local-dir))))

(defvar my/ssh-dashboard-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map special-mode-map)
    (dolist (binding '(("a" . my/ssh-dashboard-add) ("s" . my/ssh-dashboard-choose)
                       ("t" . my/ssh-dashboard-terminal) ("f" . my/ssh-dashboard-files)
                       ("u" . my/ssh-dashboard-upload) ("d" . my/ssh-dashboard-download)
                       ("g" . my/ssh-dashboard-render) ("m" . my/ssh-dashboard-mesh-menu)))
      (define-key map (kbd (car binding)) (cdr binding)))
    map))

(define-key my/ssh-dashboard-mode-map (kbd "m") #'my/ssh-dashboard-mesh-menu)

(define-derived-mode my/ssh-dashboard-mode special-mode "SSH 工作台"
  "按主机组织远程终端、文件和传输。"
  (setq-local truncate-lines t)
  (display-line-numbers-mode -1))

(defun my/ssh-dashboard-mesh-load ()
  "Load Mesh only after the running Emacs has loaded a compatible EGFX."
  (let ((file (or (symbol-file 'egfx-available-p 'defun) "")))
    (when (and (string-match "/egfx-\\([0-9.]+\\)/" file)
               (version< (match-string 1 file) "0.2.7"))
      (user-error "新版 EGFX 已安装；请重启 Emacs 后使用 Mesh")))
  (unless (require 'egfx-mesh nil t)
    (user-error "Mesh 尚未安装或未加载；重启 Emacs 后重试")))

(defun my/ssh-dashboard-mesh-connect ()
  "Connect the selected server using Mesh."
  (interactive)
  (my/ssh-dashboard-directory)
  (my/ssh-dashboard-mesh-load)
  (when (yes-or-no-p (format "Mesh 将在 %s 部署守护进程，必要时可能添加 SSH 公钥；继续？ "
                             my/ssh-dashboard-selected-host))
    (egfx-mesh-connect my/ssh-dashboard-selected-host)))

(defun my/ssh-dashboard-mesh-terminal ()
  "Open or restore a persistent terminal on a selected Mesh node."
  (interactive)
  (my/ssh-dashboard-mesh-load)
  (pcase (completing-read "持久终端：" '("打开或新建" "恢复已有会话") nil t)
    ("打开或新建" (let ((current-prefix-arg '(4))) (call-interactively #'egfx-mesh-shell-named)))
    ("恢复已有会话" (call-interactively #'egfx-mesh-term-list))))

(defun my/ssh-dashboard-mesh-search ()
  "Search files on a selected Mesh node."
  (interactive)
  (my/ssh-dashboard-mesh-load)
  (let ((current-prefix-arg '(4))) (call-interactively #'egfx-mesh-rg)))

(defun my/ssh-dashboard-mesh-port ()
  "Select a remote node and forward a port to the local machine."
  (interactive)
  (my/ssh-dashboard-mesh-load)
  (let* ((result (call-interactively #'egfx-mesh-mount-port))
         (port (alist-get 'local_port result)))
    (when (and (integerp port) (> port 0) (< port 65536))
      (unless (fboundp 'my/embedded-browser-open) (require 'init-browse))
      (my/embedded-browser-open (format "http://127.0.0.1:%d/" port)))))

(defun my/ssh-dashboard-mesh-menu ()
  "Select an optional Mesh enhancement."
  (interactive)
  (pcase (completing-read "Mesh 增强：" '("连接当前服务器" "持久终端" "远程搜索" "端口转发") nil t)
    ("连接当前服务器" (my/ssh-dashboard-mesh-connect))
    ("持久终端" (my/ssh-dashboard-mesh-terminal))
    ("远程搜索" (my/ssh-dashboard-mesh-search))
    ("端口转发" (my/ssh-dashboard-mesh-port))))

;; Graphical view uses the same EGAF palette as Bear.  The underlying special
;; mode remains available if EGAF/GPU is unavailable and continues to own keys.
(defvar my/ssh-dashboard-app nil)
(defvar my/ssh-dashboard-mount-timer nil)

(defun my/ssh-dashboard-app-live-p ()
  (and (fboundp 'egaf-live-p) (egaf-live-p my/ssh-dashboard-app)))

(defun my/ssh-dashboard-click (command &optional host)
  "Return an EGAF callback for COMMAND, operating in the dashboard window."
  (lambda (_event)
    (let ((window (and (my/ssh-dashboard-app-live-p)
                       (egaf-app-window my/ssh-dashboard-app))))
      (when (window-live-p window)
        (with-selected-window window
          (if host (funcall command host) (call-interactively command)))))))

(defun my/ssh-dashboard-host-card (host)
  (let* ((buffer (get-buffer my/ssh-dashboard-buffer))
         (selected (and buffer (equal host (buffer-local-value 'my/ssh-dashboard-selected-host buffer))))
         (count (length (my/ssh-dashboard-sessions host))))
    (egaf-hstack :width 'fill :height 64.0 :padding '(11 15) :gap 12.0 :align 'center
                 :bg (if selected "#303047" "#20222c")
                 :border (if selected "#a99acb" "#343847") :border-width 1.0 :radius 12.0
                 :hover (list :bg "#292d3a")
                 :on-click (my/ssh-dashboard-click #'my/ssh-dashboard-select host)
      (egaf-shape 'circle :width 9.0 :height 9.0 :r 4.5 :fill (if (> count 0) "#83c8bb" "#74798b"))
      (egaf-vstack :flex 1.0 :gap 4.0
        (egaf-text host :size 14.0 :weight 'bold :color "#eeeaf2" :ellipsis t)
        (egaf-text (if (> count 0) (format "%d 个活动终端" count) "未发现活动终端")
                   :size 11.0 :color (if (> count 0) "#83c8bb" "#9693a7")))
      (egaf-text (if selected "当前" "选择 ›") :size 11.0 :color (if selected "#c4a6ee" "#9693a7")))))

(defun my/ssh-dashboard-action-card (title subtitle key color command)
  (egaf-vstack :height 90.0 :padding '(13 15) :gap 7.0
               :bg "#20232e" :border "#34394a" :border-width 1.0 :radius 12.0
               :hover (list :bg "#2a2d3b")
               :on-click (my/ssh-dashboard-click command)
    (egaf-hstack :width 'fill :align 'center :justify 'between
      (egaf-hstack :gap 8.0 :align 'center
        (egaf-shape 'circle :width 8.0 :height 8.0 :r 4.0 :fill color)
        (egaf-text title :size 14.0 :weight 'bold :color "#eeeaf2"))
      (egaf-text key :size 11.0 :color "#9895a9"))
    (egaf-text subtitle :size 11.0 :color "#aaa8b8" :ellipsis t)))

(defun my/ssh-dashboard-graphical-render (_app _style width height)
  "Draw the SSH workspace with responsive host and action cards."
  (let* ((buffer (get-buffer my/ssh-dashboard-buffer))
         (selected (and buffer (buffer-local-value 'my/ssh-dashboard-selected-host buffer)))
         (hosts (my/ssh-config-hosts))
         (card-width (max 220.0 (min 1200.0 (- width 56.0)))))
    (egaf-box :width 'fill :height 'fill :bg "#14151a" :align 'center :justify 'center
      (egaf-scroll :width card-width :height (max 80.0 (- height 24.0)) :show-scrollbar nil
        (egaf-vstack :width 'fill :padding '(18 4) :gap 16.0
          (egaf-hstack :width 'fill :justify 'between :align 'center
            (egaf-vstack :gap 4.0
              (egaf-text "REMOTE  /  WORKSPACE" :size 11.0 :weight 'bold :color "#c4a6ee")
              (egaf-text "远程工作台" :size 23.0 :weight 'bold :color "#eeeaf2"))
            (egaf-button "+ 添加服务器" :variant 'ghost :size 'sm
                         :on-click (my/ssh-dashboard-click #'my/ssh-dashboard-add)))
          (egaf-text "选择服务器，继续终端和文件工作" :size 12.0 :color "#a8a6b8")
          (egaf-hstack :width 'fill :justify 'between :align 'center
            (egaf-text "服务器" :size 16.0 :weight 'bold :color "#eeeaf2")
            (egaf-button "刷新" :variant 'ghost :size 'xs
                         :on-click (my/ssh-dashboard-click #'my/ssh-dashboard-render)))
          (if hosts
              (apply #'egaf-vstack :width 'fill :gap 8.0 (mapcar #'my/ssh-dashboard-host-card hosts))
            (egaf-vstack :width 'fill :padding '(20 18) :gap 8.0 :bg "#1c1e28"
                         :border "#343747" :border-width 1.0 :radius 12.0
              (egaf-text "还没有服务器" :size 14.0 :weight 'bold :color "#eeeaf2")
              (egaf-text "点击右上角添加，或使用 SSH 配置中的主机。" :size 11.0 :color "#aaa8b8")))
          (egaf-vstack :width 'fill :padding '(18 18) :gap 12.0
                       :bg "#1c1e28" :border "#343747" :border-width 1.0 :radius 14.0
            (egaf-hstack :width 'fill :justify 'between :align 'center
              (egaf-vstack :gap 5.0
                (egaf-text "当前服务器" :size 11.0 :color "#a8a6b8")
                (egaf-text (or selected "请先添加服务器") :size 17.0 :weight 'bold :color "#eeeaf2" :ellipsis t))
              (egaf-text "SSH" :size 11.0 :weight 'bold :color "#83c8bb"))
            (egaf-grid :width 'fill :cols (if (< width 660) 2 3) :gap 9.0
              (my/ssh-dashboard-action-card "打开终端" "进入远程 Ghostel" "T" "#c4a6ee" #'my/ssh-dashboard-terminal)
              (my/ssh-dashboard-action-card "浏览文件" "打开远程目录" "F" "#83c8bb" #'my/ssh-dashboard-files)
              (my/ssh-dashboard-action-card "活动终端" "切换到已有会话" "" "#8fbbe9" #'my/ssh-dashboard-sessions-menu)
              (my/ssh-dashboard-action-card "上传文件" "从本机发送" "U" "#e6bd86" #'my/ssh-dashboard-upload)
              (my/ssh-dashboard-action-card "下载文件" "保存到本机" "D" "#8fbbe9" #'my/ssh-dashboard-download)
              (my/ssh-dashboard-action-card "管理连接" "服务器与连接设置" "" "#d2a8dc" #'my/ssh-manage)))
          (egaf-vstack :width 'fill :padding '(18 18) :gap 12.0
                       :bg "#1c1e28" :border "#343747" :border-width 1.0 :radius 14.0
            (egaf-hstack :width 'fill :justify 'between :align 'center
              (egaf-vstack :gap 4.0
                (egaf-text "Mesh 增强" :size 16.0 :weight 'bold :color "#eeeaf2")
                (egaf-text "按需连接；持久终端与 Ghostel 分开" :size 11.0 :color "#a8a6b8"))
              (egaf-button "连接当前服务器" :variant 'ghost :size 'xs
                           :on-click (my/ssh-dashboard-click #'my/ssh-dashboard-mesh-connect)))
            (egaf-grid :width 'fill :cols (if (< width 660) 2 3) :gap 9.0
              (my/ssh-dashboard-action-card "持久终端" "打开或恢复会话" "" "#c4a6ee" #'my/ssh-dashboard-mesh-terminal)
              (my/ssh-dashboard-action-card "远程搜索" "搜索服务器内容" "" "#e6bd86" #'my/ssh-dashboard-mesh-search)
              (my/ssh-dashboard-action-card "端口转发" "本地预览远程服务" "" "#8fbbe9" #'my/ssh-dashboard-mesh-port)))
          (egaf-text "M Mesh  ·  A 添加  ·  S 选择  ·  T 终端  ·  F 文件  ·  U 上传  ·  D 下载  ·  G 刷新  ·  Q 返回"
                     :size 10.0 :color "#918fa1" :ellipsis t))))))

(defun my/ssh-dashboard-refresh-graphic (&rest _ignored)
  (when (my/ssh-dashboard-app-live-p)
    (ignore-errors (egaf-refresh my/ssh-dashboard-app))))

(defun my/ssh-dashboard-attach-graphic ()
  "Mount the graphical view when the dashboard is visible."
  (setq my/ssh-dashboard-mount-timer nil)
  (let* ((buffer (get-buffer my/ssh-dashboard-buffer))
         (window (and buffer (get-buffer-window buffer t))))
    (when (and (window-live-p window) (display-graphic-p (window-frame window))
               (not (my/ssh-dashboard-app-live-p)))
      (condition-case err
          (when (and (require 'egaf nil t) (egfx-available-p 'gpu (window-frame window)))
            (with-current-buffer buffer
              (setq my/ssh-dashboard-app
                    (egaf-mount :name 'my-ssh-dashboard :buffer buffer :window window
                                :width (window-body-width window t) :height (window-body-height window t)
                                :backend 'gpu :key-mode 'emacs :render #'my/ssh-dashboard-graphical-render))))
        (error (message "SSH 图形工作台不可用，已使用文字界面：%s" (error-message-string err)))))))

(defun my/ssh-dashboard-sync-graphic (&optional _frame)
  "Unmount a hidden dashboard and remount it when shown again."
  (let ((buffer (get-buffer my/ssh-dashboard-buffer)))
    (when (and (my/ssh-dashboard-app-live-p)
               (let ((window (egaf-app-window my/ssh-dashboard-app)))
                 (or (not (window-live-p window)) (not (eq (window-buffer window) buffer)))))
      (egaf-unmount my/ssh-dashboard-app)
      (setq my/ssh-dashboard-app nil))
    (when (and buffer (get-buffer-window buffer t)
               (not (my/ssh-dashboard-app-live-p)) (not (timerp my/ssh-dashboard-mount-timer)))
      (setq my/ssh-dashboard-mount-timer (run-with-idle-timer 0.1 nil #'my/ssh-dashboard-attach-graphic)))))

(unless (advice-member-p #'my/ssh-dashboard-refresh-graphic 'my/ssh-dashboard-render)
  (advice-add 'my/ssh-dashboard-render :after #'my/ssh-dashboard-refresh-graphic))
(add-hook 'window-buffer-change-functions #'my/ssh-dashboard-sync-graphic)

(defun my/ssh-dashboard ()
  "Open the SSH workspace without making a network connection."
  (interactive)
  (let ((buffer (get-buffer-create my/ssh-dashboard-buffer)))
    (with-current-buffer buffer
      (unless (derived-mode-p 'my/ssh-dashboard-mode) (my/ssh-dashboard-mode))
      (my/ssh-dashboard-render))
    (pop-to-buffer buffer)
    (my/ssh-dashboard-sync-graphic)))

(global-set-key (kbd "C-c s s") #'my/ssh-dashboard)
(provide 'init-ssh-dashboard)
;;; init-ssh-dashboard.el ends here
