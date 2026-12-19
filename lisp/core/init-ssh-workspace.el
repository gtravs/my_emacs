;;; init-ssh-workspace.el --- 远程工作区 -*- lexical-binding: t; -*-
(require 'cl-lib)
(require 'button)
(require 'face-remap)
(require 'init-ssh-dashboard)

(defvar my/ssh-workspace-sidebar-buffer "*远程导航*")
(defvar my/ssh-workspace-web-buffer "*远程 Web 服务*")
(defvar my/ssh-workspace-transfers-buffer "*远程传输*")
(defvar my/ssh-workspace-host nil)
(defvar my/ssh-workspace-window nil)
(defvar my/ssh-workspace-sidebar-app nil)
(defvar my/ssh-workspace-content-app nil)
(defvar my/ssh-workspace-transfer-app nil)
(defvar my/ssh-workspace-mount-timer nil)
(defvar my/ssh-workspace-forwardings (make-hash-table :test #'equal))
(defvar my/ssh-workspace-forward-stale (make-hash-table :test #'equal))
(defvar my/ssh-workspace-services (make-hash-table :test #'equal))
(defvar my/ssh-workspace-service-status (make-hash-table :test #'equal))
(defvar my/ssh-workspace-service-generation 0)
(defvar my/ssh-workspace-pane 'web)
(defvar my/ssh-workspace-host-views (make-hash-table :test #'equal))
(defvar my/ssh-workspace-connection-state (make-hash-table :test #'equal))

(defun my/ssh-workspace-current-host ()
  (unless (and (stringp my/ssh-workspace-host) (my/ssh-valid-host-p my/ssh-workspace-host)
               (not (string-prefix-p "-" my/ssh-workspace-host)))
    (user-error "请先选择有效的服务器"))
  my/ssh-workspace-host)

(defun my/ssh-workspace-content-window ()
  (unless (and (window-live-p my/ssh-workspace-window)
               (not (window-parameter my/ssh-workspace-window 'window-side)))
    (setq my/ssh-workspace-window
          (cl-find-if (lambda (w) (not (window-parameter w 'window-side))) (window-list))))
  (unless (window-live-p my/ssh-workspace-window) (user-error "没有可用的内容窗口"))
  my/ssh-workspace-window)

(defun my/ssh-workspace-show-buffer (buffer &optional focus)
  (let ((window (my/ssh-workspace-content-window)))
    (set-window-buffer window buffer)
    (when focus (select-window window))))

(defun my/ssh-workspace-refresh-views ()
  (dolist (entry `((,my/ssh-workspace-sidebar-app . ,my/ssh-workspace-sidebar-buffer)
                   (,my/ssh-workspace-content-app . ,my/ssh-workspace-web-buffer)
                   (,my/ssh-workspace-transfer-app . ,my/ssh-workspace-transfers-buffer)))
    (let ((app (car entry)) (buffer (get-buffer (cdr entry))))
      (when (and (fboundp 'egaf-live-p) (egaf-live-p app)
                 (window-live-p (egaf-app-window app))
                 (eq (window-buffer (egaf-app-window app)) buffer))
        (ignore-errors (egaf-refresh app))))))

(defun my/ssh-workspace-save-view ()
  (when (and my/ssh-workspace-host (memq my/ssh-workspace-pane '(terminal files))
             (window-live-p my/ssh-workspace-window))
    (let ((buffer (window-buffer my/ssh-workspace-window)))
      (when (and (buffer-live-p buffer)
                 (with-current-buffer buffer
                   (let ((user (file-remote-p default-directory 'user))
                         (host (file-remote-p default-directory 'host)))
                     (and host (equal my/ssh-workspace-host
                                      (concat (if user (concat user "@") "") host))))))
        (puthash my/ssh-workspace-host (cons my/ssh-workspace-pane buffer) my/ssh-workspace-host-views)))))

(defun my/ssh-workspace-select-host (host)
  (unless (member host (my/ssh-config-hosts)) (user-error "服务器已不存在"))
  (my/ssh-workspace-save-view)
  (setq my/ssh-workspace-host host)
  (let ((view (gethash host my/ssh-workspace-host-views)))
    (if (and view (buffer-live-p (cdr view)))
        (progn (setq my/ssh-workspace-pane (car view))
               (my/ssh-workspace-show-buffer (cdr view))
               (my/ssh-workspace-refresh-views))
      (my/ssh-workspace-web))))

(defun my/ssh-workspace-choose-host ()
  (interactive)
  (let ((hosts (my/ssh-config-hosts)))
    (unless hosts (user-error "没有服务器；请先添加"))
    (let* ((choices (mapcar (lambda (host) (cons (my/ssh-host-display-name host) host))
                            (my/ssh-host-sort hosts)))
           (chosen (completing-read "服务器：" choices nil t)))
      (my/ssh-workspace-select-host (cdr (assoc chosen choices))))))

(defun my/ssh-workspace-add-host ()
  (interactive)
  (let* ((dir (my/ssh-read-directory t)) (user (file-remote-p dir 'user))
         (host (file-remote-p dir 'host)))
    (setq my/ssh-workspace-host (concat (if user (concat user "@") "") host))
    (my/ssh-workspace-web)))

(defun my/ssh-workspace-connect-ssh ()
  "Connect through TRAMP so SSH can prompt for host trust and password."
  (interactive)
  (message "正在连接 SSH；需要时请在提示区确认主机密钥或输入密码")
  (my/ssh-workspace-files))

(defun my/ssh-workspace-terminal ()
  "Show or create a Ghostel for the selected server in the content window."
  (interactive)
  (let* ((host (my/ssh-workspace-current-host))
         (sessions (my/ssh-dashboard-sessions host))
         (window (my/ssh-workspace-content-window)))
    (setq my/ssh-workspace-pane 'terminal)
    (with-selected-window window
      (let ((buffer (or (car sessions)
                        (let ((default-directory (format "/ssh:%s:~/" host)))
                          (my/ssh-remember-host host)
                          (my/ghostel--create "*SSH 终端*")))))
        (set-window-buffer window buffer)))
    (select-window window)
    (my/ssh-workspace-refresh-views)))

(defun my/ssh-workspace-new-terminal ()
  "Create another Ghostel terminal for the selected host."
  (interactive)
  (let ((host (my/ssh-workspace-current-host)) (window (my/ssh-workspace-content-window)))
    (setq my/ssh-workspace-pane 'terminal)
    (with-selected-window window
      (let ((default-directory (format "/ssh:%s:~/" host)))
        (my/ssh-remember-host host)
        (set-window-buffer window (my/ghostel--create "*SSH 终端*"))))
    (select-window window)
    (my/ssh-workspace-refresh-views)))

(defun my/ssh-workspace-select-session ()
  "Select any live remote Ghostel session across all hosts."
  (interactive)
  (let* ((sessions (my/ssh-active-terminals)))
    (unless sessions (user-error "没有活动的远程 Ghostel 终端"))
    (let* ((choice (completing-read "选择远程终端（服务器 · 会话）：" sessions nil t))
           (buffer (cdr (assoc choice sessions))))
      (unless (buffer-live-p buffer) (user-error "终端已关闭"))
      (my/ssh-workspace-save-view)
      (with-current-buffer buffer
        (let ((user (file-remote-p default-directory 'user))
              (host (file-remote-p default-directory 'host)))
          (setq my/ssh-workspace-host (concat (if user (concat user "@") "") host))))
      (setq my/ssh-workspace-pane 'terminal)
      (my/ssh-workspace-show-buffer buffer t)
      (my/ssh-workspace-refresh-views))))

(defun my/ssh-workspace-manage-terminal ()
  "Select a live terminal of this server and manage it."
  (interactive)
  (let* ((host (my/ssh-workspace-current-host))
         (sessions (my/ssh-dashboard-sessions host)))
    (unless sessions (user-error "该服务器没有活动终端"))
    (let* ((selected (completing-read "选择终端：" (mapcar #'buffer-name sessions) nil t))
           (buffer (get-buffer selected)))
      (unless (and (buffer-live-p buffer) (memq buffer (my/ssh-dashboard-sessions host)))
        (user-error "该终端已关闭"))
      (pcase (completing-read "终端操作：" '("切换到终端" "重命名终端" "中断前台程序") nil t)
        ("切换到终端" (setq my/ssh-workspace-pane 'terminal)
         (my/ssh-workspace-show-buffer buffer t) (my/ssh-workspace-refresh-views))
        ("重命名终端" (with-current-buffer buffer
                         (rename-buffer (read-string "终端名称：" (buffer-name)) t))
         (my/ssh-workspace-refresh-views))
        ("中断前台程序" (with-current-buffer buffer
                          (unless (yes-or-no-p (format "中断 %s 的前台程序？" (buffer-name))) (user-error "已取消"))
                          (my/ghostel-interrupt-foreground)))))))

(defun my/ssh-workspace-files ()
  "Show the selected server's Dired in the content window."
  (interactive)
  (let* ((host (my/ssh-workspace-current-host))
         (window (my/ssh-workspace-content-window))
         (saved (my/ssh-host-get host "directory"))
         (dir (format "/ssh:%s:%s" host (if (and (stringp saved) (string-prefix-p "/" saved)) saved "~/"))))
    (setq my/ssh-workspace-pane 'files)
    (with-selected-window window
      (set-window-buffer window (dired-noselect dir)))
    (select-window window)
    (my/ssh-workspace-refresh-views)))

(defun my/ssh-workspace-node (host)
  "Return HOST only if it is a live remote Mesh node; never select local."
  (when (and (featurep 'egfx-mesh) (egfx-mesh-connected-p)
             (member host (remove "local" (egfx-mesh-live-nodes)))) host))

(defun my/ssh-workspace-mesh-status (host)
  "Return an honest Mesh connection status, not server reachability."
  (cond ((my/ssh-workspace-node host) 'connected)
        ((eq (gethash host my/ssh-workspace-connection-state) 'connecting) 'connecting)
        ((eq (gethash host my/ssh-workspace-connection-state) 'failed) 'failed)
        (t 'disconnected)))

(defun my/ssh-workspace-mesh-label (host)
  (pcase (my/ssh-workspace-mesh-status host)
    ('connected "Mesh 已连接") ('connecting "Mesh 连接中…")
    ('failed "Mesh 连接失败") (_ "Mesh 未连接")))

(defun my/ssh-workspace-mesh-color (host)
  (pcase (my/ssh-workspace-mesh-status host)
    ('connected "#83c8bb") ('connecting "#e7c18a")
    ('failed "#ef8d91") (_ "#888b9b")))

(defun my/ssh-workspace-connect-mesh ()
  "Explicitly connect the selected server to Mesh without blocking on SSH."
  (interactive)
  (let ((host (my/ssh-workspace-current-host)))
    (condition-case err
        (progn
          (my/ssh-dashboard-mesh-load)
          (unless (egfx-mesh-connected-p) (egfx-mesh-ensure-connected t))
          (cond
           ((my/ssh-workspace-node host) (message "Mesh 存在节点记录；服务器状态请以 SSH 测试为准"))
           ((eq (gethash host my/ssh-workspace-connection-state) 'connecting)
            (message "Mesh 正在连接：%s" host))
           ((yes-or-no-p (format "Mesh 将在 %s 部署守护进程，必要时可能添加 SSH 公钥；继续？ " host))
            (puthash host 'connecting my/ssh-workspace-connection-state)
            (puthash host "正在连接…" my/ssh-workspace-service-status)
            (my/ssh-workspace-refresh-views)
            (egfx-mesh-connect-async host "split"
              (lambda (_real-host _response)
                (remhash host my/ssh-workspace-connection-state)
                (puthash host "已连接，正在查找服务…" my/ssh-workspace-service-status)
                (my/ssh-workspace-refresh-views)
                (when (equal host my/ssh-workspace-host) (my/ssh-workspace-refresh-services)))
              (lambda (error-message)
                (puthash host 'failed my/ssh-workspace-connection-state)
                (puthash host (format "连接失败：%s" error-message) my/ssh-workspace-service-status)
                (my/ssh-workspace-refresh-views))))))
      (error
       (puthash host 'failed my/ssh-workspace-connection-state)
       (puthash host (format "连接失败：%s" (error-message-string err)) my/ssh-workspace-service-status)
       (my/ssh-workspace-refresh-views)
       (message "Mesh 连接失败：%s" (error-message-string err))))))

(defun my/ssh-workspace-reconnect-mesh ()
  "Reconnect the selected Mesh node after explicit confirmation."
  (interactive)
  (let ((host (my/ssh-workspace-current-host)))
    (unless (and (featurep 'egfx-mesh) (egfx-mesh-connected-p))
      (user-error "本地 Mesh 未连接，请使用连接 Mesh"))
    (when (yes-or-no-p (format "重新连接 %s 的 Mesh？现有 Mesh 转发会暂时失效。" host))
      (puthash host "正在断开旧 Mesh 连接…" my/ssh-workspace-service-status)
      (my/ssh-workspace-refresh-views)
      (egfx-mesh-rpc-async "remote.disconnect" `(("host" . ,host))
        (lambda (result)
          (run-hook-with-args 'egfx-mesh-remote-changed-hook 'disconnect host result)
          (if (equal host my/ssh-workspace-host)
              (run-at-time 0 nil #'my/ssh-workspace-connect-mesh)
            (puthash host "旧 Mesh 连接已断开；选择服务器后重新连接" my/ssh-workspace-service-status)
            (my/ssh-workspace-refresh-views)))
        (lambda (err)
          (puthash host (format "断开旧 Mesh 连接失败：%s" (my/ssh-workspace-error-text err)) my/ssh-workspace-service-status)
          (my/ssh-workspace-refresh-views))))))

(defun my/ssh-workspace-error-text (value)
  (if (listp value) (or (alist-get 'message value) (format "%s" value)) (format "%s" value)))

(defun my/ssh-workspace-refresh-services ()
  "Discover ports for the selected node asynchronously."
  (interactive)
  (let ((host (my/ssh-workspace-current-host)) (generation (cl-incf my/ssh-workspace-service-generation)))
    ;; Attach only to a running local daemon; do not bootstrap a remote host here.
    (when (and (require 'egfx-mesh nil t) (not (egfx-mesh-connected-p)))
      (ignore-errors (egfx-mesh-ensure-connected nil)))
    (if (not (my/ssh-workspace-node host))
        (progn (remhash host my/ssh-workspace-services)
               (puthash host "尚未连接 Mesh；可点击连接。" my/ssh-workspace-service-status)
               (my/ssh-workspace-refresh-views))
      (puthash host "正在查找服务…" my/ssh-workspace-service-status)
      (my/ssh-workspace-refresh-views)
      (egfx-mesh-rpc-async "mesh.telemetry" nil
        (lambda (result)
          (when (and (= generation my/ssh-workspace-service-generation)
                     (equal host my/ssh-workspace-host))
            (let* ((nodes (append (alist-get 'nodes result) nil))
                   (node (cl-find-if (lambda (item) (equal (alist-get 'node item) host)) nodes))
                   (ports (and node (append (alist-get 'dev_ports node) nil))))
              (puthash host ports my/ssh-workspace-services)
              (puthash host (if node (if ports "已发现的服务" "没有发现服务，可手动输入端口。")
                              "未收到此服务器的数据，请稍后重试。") my/ssh-workspace-service-status)
              (my/ssh-workspace-refresh-views))))
        (lambda (error-data)
          (when (= generation my/ssh-workspace-service-generation)
            (remhash host my/ssh-workspace-services)
            (puthash host (format "获取服务失败：%s" (my/ssh-workspace-error-text error-data))
                     my/ssh-workspace-service-status)
            (my/ssh-workspace-refresh-views)))))))

(defun my/ssh-workspace-open-browser (port)
  (unless (and (integerp port) (< 0 port 65536)) (user-error "本地转发端口无效"))
  (unless (require 'egfx-browser nil t) (user-error "EGFX Browser 不可用"))
  (with-selected-window (my/ssh-workspace-content-window)
    (if (fboundp 'egfx-browser--open-with-options)
        (egfx-browser--open-with-options (format "http://127.0.0.1:%d/" port) :profile-name "default")
      (egfx-browser-open (format "http://127.0.0.1:%d/" port) nil))))

(defun my/ssh-workspace-open-port (port)
  "Reuse or establish the selected host's forwarding for PORT."
  (interactive (list (read-number "远程 Web 端口：" 8080)))
  (unless (and (integerp port) (< 0 port 65536)) (user-error "端口范围应为 1–65535"))
  (let* ((host (my/ssh-workspace-current-host)) (key (cons host port))
         (existing (gethash key my/ssh-workspace-forwardings))
         (stale-local (and (gethash key my/ssh-workspace-forward-stale) existing)))
    (unless (my/ssh-workspace-node host) (user-error "请先将当前服务器连接到 Mesh"))
    (when (gethash key my/ssh-workspace-forward-stale)
      (remhash key my/ssh-workspace-forward-stale)
      (remhash key my/ssh-workspace-forwardings)
      (setq existing nil))
    (cond
     ((integerp existing) (my/ssh-workspace-open-browser existing))
     ((eq existing 'pending) (message "正在创建端口转发…"))
     (t
      (puthash key 'pending my/ssh-workspace-forwardings)
      (my/ssh-workspace-refresh-views)
      (egfx-mesh-rpc-async "remote.mount_port" `(("host" . ,host) ("remote_port" . ,port))
        (lambda (result)
          (let ((local (alist-get 'local_port result)))
            (if (and (integerp local) (< 0 local 65536))
                (progn (puthash key local my/ssh-workspace-forwardings)
                       (my/ssh-workspace-refresh-views)
                       (if (equal host my/ssh-workspace-host)
                           (run-at-time 0 nil (lambda () (my/ssh-workspace-open-browser local)))
                         (message "端口转发已就绪：%s :%d" host port)))
              (if (integerp stale-local)
                  (progn (puthash key stale-local my/ssh-workspace-forwardings)
                         (puthash key t my/ssh-workspace-forward-stale))
                (remhash key my/ssh-workspace-forwardings))
              (message "转发失败：未返回有效的本地端口")
              (my/ssh-workspace-refresh-views))))
        (lambda (error-data)
          (if (integerp stale-local)
              (progn (puthash key stale-local my/ssh-workspace-forwardings)
                     (puthash key t my/ssh-workspace-forward-stale))
            (remhash key my/ssh-workspace-forwardings))
          (message "端口转发失败：%s" (my/ssh-workspace-error-text error-data))
          (my/ssh-workspace-refresh-views)))))))

(defun my/ssh-workspace-copy-port (port)
  "Copy this session's loopback URL for PORT."
  (let* ((host (my/ssh-workspace-current-host))
         (local (gethash (cons host port) my/ssh-workspace-forwardings)))
    (unless (and (integerp local) (not (gethash (cons host port) my/ssh-workspace-forward-stale)))
      (user-error "转发尚未就绪，请先恢复"))
    (kill-new (format "http://127.0.0.1:%d/" local))
    (message "本地访问地址已复制")))

(defun my/ssh-workspace-unmount-port (host port)
  "Stop an owned forwarding, without stopping its remote service."
  (let ((key (cons host port)))
    (unless (and (featurep 'egfx-mesh) (egfx-mesh-connected-p)) (user-error "Mesh 未连接"))
    (egfx-mesh-rpc-async "remote.unmount_port" `(("host" . ,host) ("remote_port" . ,port))
      (lambda (_result) (remhash key my/ssh-workspace-forwardings)
        (remhash key my/ssh-workspace-forward-stale) (my/ssh-workspace-refresh-views))
      (lambda (err) (message "断开转发失败：%s" (my/ssh-workspace-error-text err))))))

(defun my/ssh-workspace-mesh-forward-event (action host _result)
  "Mark owned forwards stale when Mesh explicitly disconnects."
  (when (eq action 'disconnect)
    (maphash (lambda (key _value)
               (when (or (equal host "all") (equal (car key) host))
                 (puthash key t my/ssh-workspace-forward-stale)))
             my/ssh-workspace-forwardings)
    (my/ssh-workspace-refresh-views)))
(with-eval-after-load 'egfx-mesh-client
  (add-hook 'egfx-mesh-remote-changed-hook #'my/ssh-workspace-mesh-forward-event))

(defun my/ssh-workspace-web ()
  "Show the selected server's Web services in the content window."
  (interactive)
  (setq my/ssh-workspace-pane 'web)
  (with-current-buffer (get-buffer-create my/ssh-workspace-web-buffer)
    (unless (derived-mode-p 'my/ssh-workspace-web-mode) (my/ssh-workspace-web-mode))
    (my/ssh-workspace-web-text))
  (my/ssh-workspace-show-buffer (get-buffer my/ssh-workspace-web-buffer))
  (my/ssh-workspace-refresh-views)
  (when my/ssh-workspace-host (my/ssh-workspace-refresh-services)))

(defun my/ssh-workspace-web-text ()
  (let ((inhibit-read-only t))
    (erase-buffer)
    (insert "远程 Web 服务\n\n" (or my/ssh-workspace-host "请选择服务器") "\n\n")
    (insert (or (gethash my/ssh-workspace-host my/ssh-workspace-service-status) "选择服务器以查看服务") "\n\n")
    (insert "g 刷新  ·  p 手动输入端口  ·  c 连接 Mesh\n")
    (insert "w Web · t 终端 · e 会话 · f 文件 · u 上传 · d 下载\n")
    (goto-char (point-min))))

(defvar my/ssh-workspace-web-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map special-mode-map)
    (define-key map (kbd "g") #'my/ssh-workspace-refresh-services)
    (define-key map (kbd "p") #'my/ssh-workspace-open-port)
    (define-key map (kbd "c") #'my/ssh-workspace-connect-mesh)
    map))
(define-derived-mode my/ssh-workspace-web-mode special-mode "远程 Web" (display-line-numbers-mode -1))

(defun my/ssh-workspace-button (title subtitle key command &optional color)
  (egaf-vstack :height 68.0 :padding '(10 12) :gap 5.0 :bg "#20232e"
               :border "#34394a" :border-width 1.0 :radius 10.0
               :hover (list :bg "#2b2d3b") :on-click (lambda (_event) (funcall command))
    (egaf-hstack :width 'fill :justify 'between :align 'center
      (egaf-text title :size 13.0 :weight 'bold :color (or color "#eeeaf2") :ellipsis t)
      (egaf-text key :size 10.0 :color "#aaa8b8"))
    (egaf-text subtitle :size 10.0 :color "#a8a6b8" :ellipsis t)))

(defun my/ssh-workspace-sidebar-render (_app _style width height)
  (let* ((hosts (my/ssh-host-sort (my/ssh-config-hosts)))
         (ordered (if (member my/ssh-workspace-host hosts)
                      (cons my/ssh-workspace-host (remove my/ssh-workspace-host hosts)) hosts))
         (visible (cl-subseq ordered 0 (min 5 (length ordered)))))
    (egaf-box :width 'fill :height 'fill :bg "#171820"
      (egaf-scroll :width 'fill :height (max 80.0 (- height 10.0)) :show-scrollbar nil
        (egaf-vstack :width 'fill :padding '(18 12) :gap 10.0
          (egaf-text "REMOTE" :size 10.0 :weight 'bold :color "#c4a6ee")
          (egaf-text "远程工作台" :size 19.0 :weight 'bold :color "#eeeaf2")
          (egaf-hstack :width 'fill :justify 'between :align 'center
            (egaf-text "服务器" :size 12.0 :weight 'bold :color "#aaa8b8")
            (egaf-button "+ 添加" :variant 'ghost :size 'xs :on-click (lambda (_e) (call-interactively #'my/ssh-workspace-add-host))))
          (if visible
              (apply #'egaf-vstack :width 'fill :gap 5.0
                     (mapcar (lambda (host)
                               (let ((selected (equal host my/ssh-workspace-host)))
                                 (egaf-hstack :width 'fill :height 44.0 :padding '(9 10) :gap 8.0 :align 'center
                                              :radius 9.0 :bg (if selected "#303047" "#20222c")
                                              :hover (list :bg "#2a2d3b")
                                              :on-click (lambda (_e) (my/ssh-workspace-select-host host))
                                   (egaf-shape 'circle :width 7.0 :height 7.0 :r 3.5
                                               :fill (my/ssh-workspace-mesh-color host))
                                   (egaf-vstack :gap 2.0 :width 'fill
                                     (egaf-text (my/ssh-host-display-name host) :size 11.0 :weight 'bold :color "#eeeaf2" :ellipsis t)
                                     (egaf-text (format "%s · %d 终端" (my/ssh-workspace-mesh-label host)
                                                        (length (my/ssh-dashboard-sessions host))) :size 9.0
                                                :color (my/ssh-workspace-mesh-color host) :ellipsis t))))) visible))
            (egaf-text "尚无服务器" :size 11.0 :color "#9693a7"))
          (egaf-button (format "选择服务器 (%d)" (length hosts)) :variant 'ghost :size 'xs
                       :on-click (lambda (_e) (my/ssh-workspace-choose-host)))
          (when my/ssh-workspace-host
            (egaf-button "连接 SSH（按需输入密码）" :variant 'ghost :size 'xs
                         :on-click (lambda (_e) (my/ssh-workspace-connect-ssh))))
          (when my/ssh-workspace-host
            (egaf-button "移除当前服务器" :variant 'ghost :size 'xs
                         :on-click (lambda (_e) (my/ssh-host-delete-current))))
          (when my/ssh-workspace-host
            (egaf-button "服务器设置" :variant 'ghost :size 'xs
                         :on-click (lambda (_e) (my/ssh-host-settings))))
          (when my/ssh-workspace-host
            (egaf-hstack :width 'fill :gap 4.0
              (egaf-button "连接诊断" :variant 'ghost :size 'xs
                           :on-click (lambda (_e) (my/ssh-check-details)))
              (egaf-text (let ((item (gethash my/ssh-workspace-host my/ssh-checks)))
                           (if item (format-time-string "检测 %H:%M:%S" (seconds-to-time (cdr item))) "尚未检测"))
                         :size 9.0 :color "#a8a6b8")))
          (when my/ssh-workspace-host
            (egaf-button "测试 SSH 连接" :variant 'ghost :size 'xs
                         :on-click (lambda (_e) (my/ssh-workspace-test-connection))))
          (when my/ssh-workspace-host
            (egaf-button (if (my/ssh-workspace-node my/ssh-workspace-host)
                             "Mesh 已登记" "连接 Mesh")
                         :variant 'ghost :size 'xs
                         :on-click (lambda (_e) (my/ssh-workspace-connect-mesh))))
          (egaf-text "工作区" :size 12.0 :weight 'bold :color "#aaa8b8")
          (my/ssh-workspace-button "Web 服务" "发现与转发" "W" #'my/ssh-workspace-web)
          (my/ssh-workspace-button "远程终端" "打开当前服务器的终端" "T" #'my/ssh-workspace-terminal)
          (my/ssh-workspace-button "选择活动终端" "跨服务器切换已有会话" "E" #'my/ssh-workspace-select-session)
          (egaf-button "管理当前服务器终端" :variant 'ghost :size 'xs
                       :on-click (lambda (_e) (my/ssh-workspace-manage-terminal)))
          (egaf-button "+ 新建当前服务器终端" :variant 'ghost :size 'xs
                       :on-click (lambda (_e) (my/ssh-workspace-new-terminal)))
          (my/ssh-workspace-button "远程文件" "Dired" "F" #'my/ssh-workspace-files)
          (my/ssh-workspace-button "文件传输" "队列与进度" "U/D" #'my/ssh-workspace-show-transfers)
          (egaf-text "a 添加 · s 服务器 · c 连接 · p 测试" :size 10.0 :color "#9693a7" :ellipsis t))))))

(defun my/ssh-workspace-web-render (_app _style width height)
  (let* ((host my/ssh-workspace-host) (status (or (gethash host my/ssh-workspace-service-status) "选择服务器"))
         (ports (gethash host my/ssh-workspace-services)) (forwards nil)
         (card-width (max 220.0 (min 1100.0 (- width 52.0)))))
    (maphash (lambda (key value) (when (equal (car key) host) (push (cons (cdr key) value) forwards)))
             my/ssh-workspace-forwardings)
    (egaf-box :width 'fill :height 'fill :bg "#14151a" :align 'center :justify 'center
      (egaf-scroll :width card-width :height (max 80.0 (- height 20.0)) :show-scrollbar nil
        (egaf-vstack :width 'fill :padding '(20 4) :gap 14.0
          (egaf-text "REMOTE / WEB" :size 11.0 :weight 'bold :color "#c4a6ee")
          (egaf-text "远程 Web 服务" :size 22.0 :weight 'bold :color "#eeeaf2")
          (egaf-hstack :width 'fill :justify 'between :align 'center
            (egaf-vstack :gap 4.0
              (egaf-text "当前服务器" :size 11.0 :color "#aaa8b8")
              (egaf-text (or host "请从左侧选择服务器") :size 16.0 :weight 'bold :color "#eeeaf2" :ellipsis t))
            (egaf-hstack :gap 7.0
              (egaf-button "连接 Mesh" :variant 'ghost :size 'xs :on-click (lambda (_e) (my/ssh-workspace-connect-mesh)))
              (egaf-button "重新连接" :variant 'ghost :size 'xs :on-click (lambda (_e) (my/ssh-workspace-reconnect-mesh)))
              (egaf-button "刷新" :variant 'ghost :size 'xs :on-click (lambda (_e) (my/ssh-workspace-refresh-services)))))
          (egaf-text "w Web  ·  t 终端  ·  e 会话  ·  f 文件  ·  u 上传  ·  d 下载"
                     :size 10.0 :color "#9693a7" :ellipsis t)
          (egaf-text status :size 12.0 :color "#aaa8b8" :ellipsis t)
          (when ports
            (apply #'egaf-vstack :width 'fill :gap 7.0
              (mapcar (lambda (item)
                        (let* ((number (alist-get 'port item)) (title (or (alist-get 'title item) (alist-get 'process item) "监听服务"))
                               (verified (eq (alist-get 'http_verified item) t)))
                          (my/ssh-workspace-button (format ":%s  %s" number title)
                            (if (eq (my/ssh-check-state host) 'failed)
                                "上次发现的记录 · SSH 不可用，请刷新验证"
                              (if verified "上次发现时已验证为 HTTP 服务" "上次发现的记录 · 未验证是否为 HTTP")) "打开"
                            (lambda () (my/ssh-workspace-open-port number)) "#8fbbe9"))) ports)))
          (egaf-button "+ 手动输入远程端口" :variant 'ghost :size 'sm
                       :on-click (lambda (_e) (call-interactively #'my/ssh-workspace-open-port)))
          (when forwards
            (egaf-vstack :width 'fill :gap 8.0
              (egaf-text "本次已转发" :size 15.0 :weight 'bold :color "#eeeaf2")
              (apply #'egaf-vstack :width 'fill :gap 7.0
                (mapcar (lambda (entry)
                          (let ((remote (car entry)) (local (cdr entry)))
                            (egaf-hstack :width 'fill :height 52.0 :padding '(8 12) :gap 8.0 :align 'center
                                         :bg "#20232e" :border "#34394a" :border-width 1.0 :radius 10.0
                              (egaf-text (if (integerp local) (format ":%d  →  127.0.0.1:%d%s" remote local
                                                        (cond ((gethash (cons host remote) my/ssh-workspace-forward-stale) "  · 已断开")
                                                              ((eq (my/ssh-check-state host) 'failed) "  · 状态待检查")
                                                              (t ""))) (format ":%d  正在转发…" remote))
                                         :size 12.0 :color "#eeeaf2" :flex 1.0 :ellipsis t)
                              (egaf-button (if (gethash (cons host remote) my/ssh-workspace-forward-stale) "恢复" "打开") :variant 'ghost :size 'xs
                                           :on-click (lambda (_e) (my/ssh-workspace-open-port remote)))
                              (when (and (integerp local) (not (gethash (cons host remote) my/ssh-workspace-forward-stale)))
                                (egaf-button "复制" :variant 'ghost :size 'xs
                                             :on-click (lambda (_e) (my/ssh-workspace-copy-port remote))))
                              (egaf-button "断开" :variant 'ghost :size 'xs
                                           :on-click (lambda (_e) (my/ssh-workspace-unmount-port host remote)))))) forwards)))))))))

(defcustom my/ssh-transfer-max-parallel 3
  "Maximum simultaneous background file transfers."
  :type 'integer :group 'files)
(cl-defstruct (my/ssh-transfer (:constructor my/ssh-transfer-create))
  id host direction source target status progress process output transferred)
;; Keep conflict choices outside job structs so already-running jobs remain valid.
(defvar my/ssh-transfer-overwrite-choices (make-hash-table :test #'eq))
(defvar my/ssh-transfer-renamed-targets (make-hash-table :test #'eq))
(defvar my/ssh-transfer-jobs nil)
(defvar my/ssh-transfer-next-id 0)
(defvar my/ssh-transfer-refresh-timer nil)

(defun my/ssh-transfer-refresh ()
  (setq my/ssh-transfer-refresh-timer nil)
  (when-let* ((buffer (get-buffer my/ssh-workspace-transfers-buffer)))
    (with-current-buffer buffer (my/ssh-transfer-render-text)))
  (my/ssh-workspace-refresh-views))
(defun my/ssh-transfer-schedule-refresh ()
  (unless (timerp my/ssh-transfer-refresh-timer)
    (setq my/ssh-transfer-refresh-timer (run-with-idle-timer 0.2 nil #'my/ssh-transfer-refresh))))

(defun my/ssh-transfer-running-count ()
  (cl-count-if (lambda (job) (eq (my/ssh-transfer-status job) 'running)) my/ssh-transfer-jobs))

(defun my/ssh-transfer-destination (job)
  "Return JOB's destination path after an optional explicit rename."
  (let ((name (gethash job my/ssh-transfer-renamed-targets)))
    (if name
        (concat (file-name-as-directory (my/ssh-transfer-target job)) name)
      (my/ssh-transfer-target job))))

(defun my/ssh-transfer-command (job)
  "Return a shell-free rsync command honoring JOB's explicit conflict choice."
  (let* ((host (my/ssh-transfer-host job))
         (dest (my/ssh-transfer-destination job))
         (remote (if (eq (my/ssh-transfer-direction job) 'upload) dest (my/ssh-transfer-source job)))
         (remote-spec (concat host ":" (shell-quote-argument remote)))
         (source (if (eq (my/ssh-transfer-direction job) 'upload) (my/ssh-transfer-source job) remote-spec))
         (target (if (eq (my/ssh-transfer-direction job) 'upload) remote-spec dest)))
    (unless (and (my/ssh-valid-host-p host) (not (string-prefix-p "-" host)))
      (user-error "无效的 SSH 主机"))
    (list "/usr/bin/rsync" "--progress" "--partial" "--partial-dir=.emacs-transfer-partial"
          (if (gethash job my/ssh-transfer-overwrite-choices) "--ignore-times" "--ignore-existing")
          "-e" "/usr/bin/ssh -oBatchMode=yes" "--" source target)))

(defun my/ssh-transfer-resolve-conflict (job action)
  "Retry skipped JOB after user chooses ACTION, `overwrite' or `rename'."
  (unless (eq (my/ssh-transfer-status job) 'skipped) (user-error "此任务当前不能处理重名"))
  (let* ((filename (file-name-nondirectory (directory-file-name (my/ssh-transfer-source job))))
         (target (if (gethash job my/ssh-transfer-renamed-targets)
                     (my/ssh-transfer-destination job)
                   (concat (file-name-as-directory (my/ssh-transfer-target job)) filename))))
    (pcase action
      ('overwrite
       (unless (yes-or-no-p (format "覆盖 %s 的 %s？" (if (eq (my/ssh-transfer-direction job) 'upload)
                                                              (my/ssh-transfer-host job) "本机") target))
         (user-error "已取消"))
       (puthash job t my/ssh-transfer-overwrite-choices))
      ('rename
       (let ((new-name (read-string "新的文件名（不含目录）：" filename)))
         (unless (and (not (string-empty-p new-name))
                      (not (member new-name '("." "..")))
                      (equal new-name (file-name-nondirectory new-name)))
           (user-error "请输入有效的文件名，不要包含目录"))
         (puthash job new-name my/ssh-transfer-renamed-targets)
         (remhash job my/ssh-transfer-overwrite-choices)))
      (_ (user-error "未知的处理方式")))
    (setf (my/ssh-transfer-status job) 'queued (my/ssh-transfer-progress job) 0
          (my/ssh-transfer-transferred job) nil)
    (my/ssh-transfer-start-next)))

(defun my/ssh-transfer-start-job (job)
  "Start one JOB; callbacks retain this specific job."
  (condition-case err
      (let ((process-environment (cons "LC_ALL=C" process-environment)))
        (setf (my/ssh-transfer-status job) 'running (my/ssh-transfer-output job) "")
        (setf (my/ssh-transfer-process job)
          (make-process :name (format "ssh-transfer-%d" (my/ssh-transfer-id job))
            :buffer nil :noquery t :connection-type 'pipe
            :command (my/ssh-transfer-command job)
            :filter (lambda (_proc chunk)
                      (let ((text (concat (or (my/ssh-transfer-output job) "") chunk)))
                        (setf (my/ssh-transfer-output job) (if (> (length text) 6000) (substring text -6000) text))
                        (when (string-match-p "(xfer#[0-9]+" text)
                          (setf (my/ssh-transfer-transferred job) t))
                        (let ((pos 0) value)
                          (while (string-match "\\([0-9]+\\)%" text pos)
                            (setq value (string-to-number (match-string 1 text)) pos (match-end 0)))
                          (when value (setf (my/ssh-transfer-progress job) (min 100 value))))
                        (my/ssh-transfer-schedule-refresh)))
            :sentinel (lambda (process _event)
                        (when (memq (process-status process) '(exit signal))
                          (unless (eq (my/ssh-transfer-status job) 'cancelled)
                            (setf (my/ssh-transfer-status job)
                                  (cond ((not (= (process-exit-status process) 0)) 'failed)
                                        ((or (my/ssh-transfer-transferred job) (equal (my/ssh-transfer-progress job) 100)) 'done)
                                        (t 'skipped))))
                          (my/ssh-transfer-schedule-refresh)
                          (my/ssh-transfer-start-next))))))
    (error (setf (my/ssh-transfer-status job) 'failed
                 (my/ssh-transfer-output job) (error-message-string err)))))

(defun my/ssh-transfer-start-next ()
  "Start queued jobs up to the configured concurrency limit."
  (let ((limit (max 1 (min 8 my/ssh-transfer-max-parallel))))
    (dolist (job (reverse my/ssh-transfer-jobs))
      (when (and (< (my/ssh-transfer-running-count) limit) (eq (my/ssh-transfer-status job) 'queued))
        (my/ssh-transfer-start-job job))))
  (my/ssh-transfer-schedule-refresh))

(defun my/ssh-transfer-cancel (job)
  (when (memq (my/ssh-transfer-status job) '(queued running))
    (setf (my/ssh-transfer-status job) 'cancelled)
    (when (process-live-p (my/ssh-transfer-process job)) (delete-process (my/ssh-transfer-process job)))
    (my/ssh-transfer-start-next)))
(defun my/ssh-transfer-retry (job)
  (when (memq (my/ssh-transfer-status job) '(failed cancelled))
    (setf (my/ssh-transfer-status job) 'queued (my/ssh-transfer-progress job) 0 (my/ssh-transfer-transferred job) nil)
    (my/ssh-transfer-start-next)))

(defun my/ssh-transfer-pick-files (directory prompt)
  "Select multiple ordinary files in DIRECTORY using completion."
  (let* ((default-directory directory)
         (files (mapcar #'car
                        (seq-filter (lambda (entry)
                                      (and (not (member (car entry) '("." "..")))
                                           (not (eq t (cadr entry)))))
                                    (directory-files-and-attributes directory nil nil t))))
         (selected (completing-read-multiple prompt files nil t)))
    (unless selected (user-error "没有选择文件"))
    (mapcar (lambda (f) (expand-file-name f directory)) selected)))

(defun my/ssh-transfer-enqueue (host direction source target)
  (push (my/ssh-transfer-create :id (cl-incf my/ssh-transfer-next-id) :host host
         :direction direction :source source :target target :status 'queued :progress 0)
        my/ssh-transfer-jobs))

(defun my/ssh-workspace-upload ()
  "Choose local files to upload concurrently to the selected host."
  (interactive)
  (let* ((host (my/ssh-workspace-current-host))
         (default-directory (expand-file-name "~/"))
         (local-dir (read-directory-name "本地文件所在目录：" default-directory nil t))
         (sources (my/ssh-transfer-pick-files local-dir "选择上传文件（逗号分隔）："))
         (remote-dir (read-directory-name "远程目标目录：" (format "/ssh:%s:~/" host) nil t)))
    (unless (equal (file-remote-p remote-dir) (file-remote-p (format "/ssh:%s:~/" host)))
      (user-error "目标目录必须属于当前服务器"))
    (when (file-remote-p local-dir) (user-error "请选择本地目录"))
    (let ((target (file-remote-p remote-dir 'localname)))
      (dolist (source sources) (my/ssh-transfer-enqueue host 'upload source target)))
    (my/ssh-workspace-show-transfers) (my/ssh-transfer-start-next)))

(defun my/ssh-workspace-download ()
  "Choose remote files to download concurrently from the selected host."
  (interactive)
  (let* ((host (my/ssh-workspace-current-host))
         (remote-dir (read-directory-name "远程文件所在目录：" (format "/ssh:%s:~/" host) nil t))
         (_ (unless (equal (file-remote-p remote-dir) (file-remote-p (format "/ssh:%s:~/" host)))
              (user-error "源目录必须属于当前服务器")))
         (sources (my/ssh-transfer-pick-files remote-dir "选择下载文件（逗号分隔）："))
         (default-directory (expand-file-name "~/"))
         (local-dir (read-directory-name "保存到本地目录：" default-directory nil t)))
    (when (file-remote-p local-dir) (user-error "请选择本地目录"))
    (dolist (source sources) (my/ssh-transfer-enqueue host 'download (file-remote-p source 'localname) local-dir))
    (my/ssh-workspace-show-transfers) (my/ssh-transfer-start-next)))

(defun my/ssh-transfer-status-text (job)
  (pcase (my/ssh-transfer-status job)
    ('queued "等待中") ('running (format "%d%%" (or (my/ssh-transfer-progress job) 0)))
    ('done "已完成") ('skipped "已存在或未产生传输 · 可选择覆盖或重命名") ('cancelled "已取消")
    ('failed "失败：请查看详情") (_ "未知")))

(defun my/ssh-transfer-details (job)
  (let ((message-log-max nil))
    (message "%s" (string-trim (or (my/ssh-transfer-output job) "没有详细输出")))))

(defun my/ssh-transfer-render-text ()
  (let ((inhibit-read-only t))
    (erase-buffer) (insert "文件传输

  u 上传多文件   d 下载多文件

")
    (dolist (job (reverse my/ssh-transfer-jobs))
      (insert (format "%s  %s  %s" (if (eq (my/ssh-transfer-direction job) 'upload) "↑" "↓")
                      (file-name-nondirectory (directory-file-name (my/ssh-transfer-source job)))
                      (my/ssh-transfer-status-text job)))
      (when (eq (my/ssh-transfer-status job) 'skipped)
        (insert "  ")
        (insert-text-button "覆盖" 'follow-link t
                            'action (lambda (_button) (my/ssh-transfer-resolve-conflict job 'overwrite)))
        (insert "  ")
        (insert-text-button "重命名" 'follow-link t
                            'action (lambda (_button) (my/ssh-transfer-resolve-conflict job 'rename))))
      (insert "\n"))
    (insert "
遇到已有目标可选择覆盖或重命名；后台传输需 SSH 密钥或 ssh-agent。
") (goto-char (point-min))))
(defvar my/ssh-transfer-mode-map
  (let ((map (make-sparse-keymap))) (set-keymap-parent map special-mode-map)
    (define-key map (kbd "u") #'my/ssh-workspace-upload)
    (define-key map (kbd "d") #'my/ssh-workspace-download) map))
(define-derived-mode my/ssh-transfer-mode special-mode "远程传输" (display-line-numbers-mode -1))

(defun my/ssh-workspace-install-content-keys ()
  "让远程 Web 和传输面板使用与侧栏一致的操作键。"
  (dolist (map (list my/ssh-workspace-web-mode-map my/ssh-transfer-mode-map))
    (dolist (pair '(("w" . my/ssh-workspace-web) ("t" . my/ssh-workspace-terminal)
                    ("e" . my/ssh-workspace-select-session) ("f" . my/ssh-workspace-files)
                    ("u" . my/ssh-workspace-upload) ("d" . my/ssh-workspace-download)))
      (define-key map (kbd (car pair)) (cdr pair)))))
(my/ssh-workspace-install-content-keys)

(defun my/ssh-workspace-show-transfers ()
  (interactive)
  (setq my/ssh-workspace-pane 'transfers)
  (with-current-buffer (get-buffer-create my/ssh-workspace-transfers-buffer)
    (unless (derived-mode-p 'my/ssh-transfer-mode) (my/ssh-transfer-mode))
    (my/ssh-transfer-render-text))
  (my/ssh-workspace-show-buffer (get-buffer my/ssh-workspace-transfers-buffer))
  (my/ssh-workspace-refresh-views))

(defun my/ssh-workspace-transfer-render (_app _style width height)
  (let ((card-width (max 220.0 (min 1100.0 (- width 52.0)))))
    (egaf-box :width 'fill :height 'fill :bg "#14151a" :align 'center :justify 'center
      (egaf-scroll :width card-width :height (max 80.0 (- height 20.0)) :show-scrollbar nil
        (egaf-vstack :width 'fill :padding '(20 4) :gap 14.0
          (egaf-text "REMOTE / TRANSFERS" :size 11.0 :weight 'bold :color "#c4a6ee")
          (egaf-hstack :width 'fill :justify 'between :align 'center
            (egaf-vstack :gap 4.0
              (egaf-text "文件传输" :size 22.0 :weight 'bold :color "#eeeaf2")
              (egaf-text (or my/ssh-workspace-host "请选择服务器") :size 12.0 :color "#aaa8b8"))
            (egaf-hstack :gap 6.0
              (egaf-button "上传文件" :variant 'ghost :size 'xs :on-click (lambda (_e) (my/ssh-workspace-upload)))
              (egaf-button "下载文件" :variant 'ghost :size 'xs :on-click (lambda (_e) (my/ssh-workspace-download)))))
          (egaf-text "w Web  ·  t 终端  ·  e 会话  ·  f 文件  ·  u 上传  ·  d 下载"
                     :size 10.0 :color "#9693a7" :ellipsis t)
          (egaf-text "已有目标可选择覆盖或重命名；后台传输需 SSH 密钥或 ssh-agent" :size 11.0 :color "#aaa8b8")
          (if (null my/ssh-transfer-jobs)
              (egaf-text "还没有传输任务" :size 12.0 :color "#9693a7")
            (apply #'egaf-vstack :width 'fill :gap 8.0
              (mapcar (lambda (job)
                        (let ((item job))
                          (egaf-hstack :width 'fill :height 74.0 :padding '(12 14) :gap 8.0 :align 'center
                                       :bg "#20232e" :border "#34394a" :border-width 1.0 :radius 10.0
                            (egaf-vstack :flex 1.0 :gap 5.0
                              (egaf-text (format "%s  %s" (if (eq (my/ssh-transfer-direction item) 'upload) "↑" "↓")
                                                 (file-name-nondirectory (directory-file-name (my/ssh-transfer-source item))))
                                         :size 13.0 :weight 'bold :color "#eeeaf2" :ellipsis t)
                              (egaf-text (format "%s  ·  %s" (my/ssh-transfer-host item) (my/ssh-transfer-status-text item))
                                         :size 11.0 :color "#aaa8b8" :ellipsis t))
                            (when (eq (my/ssh-transfer-status item) 'skipped)
                              (egaf-button "覆盖" :variant 'ghost :size 'xs
                                           :on-click (lambda (_e) (my/ssh-transfer-resolve-conflict item 'overwrite)))
                              (egaf-button "重命名" :variant 'ghost :size 'xs
                                           :on-click (lambda (_e) (my/ssh-transfer-resolve-conflict item 'rename))))
                            (when (memq (my/ssh-transfer-status item) '(queued running))
                              (egaf-button "取消" :variant 'ghost :size 'xs :on-click (lambda (_e) (my/ssh-transfer-cancel item))))
                            (when (memq (my/ssh-transfer-status item) '(failed cancelled))
                              (egaf-button "重试" :variant 'ghost :size 'xs :on-click (lambda (_e) (my/ssh-transfer-retry item))))
                            (when (eq (my/ssh-transfer-status item) 'failed)
                              (egaf-button "详情" :variant 'ghost :size 'xs :on-click (lambda (_e) (my/ssh-transfer-details item)))))))
                      (reverse my/ssh-transfer-jobs)))))))))

(defun my/ssh-workspace-app-live-p (app) (and (fboundp 'egaf-live-p) (egaf-live-p app)))
(defun my/ssh-workspace-sync-graphics (&optional _frame)
  "Attach views only to visible matching buffers; unmount before reuse."
  (dolist (entry `((sidebar ,my/ssh-workspace-sidebar-buffer my/ssh-workspace-sidebar-app my/ssh-workspace-sidebar-render)
                   (content ,my/ssh-workspace-web-buffer my/ssh-workspace-content-app my/ssh-workspace-web-render)
                   (transfer ,my/ssh-workspace-transfers-buffer my/ssh-workspace-transfer-app my/ssh-workspace-transfer-render)))
    (let* ((buffer (get-buffer (nth 1 entry))) (slot (nth 2 entry)) (app (symbol-value slot))
           (window (and buffer (get-buffer-window buffer t))))
      (when (and (my/ssh-workspace-app-live-p app)
                 (or (not (window-live-p (egaf-app-window app)))
                     (not (eq (window-buffer (egaf-app-window app)) buffer))))
        (egaf-unmount app) (set slot nil) (setq app nil))
      (when (and (window-live-p window) (display-graphic-p (window-frame window))
                 (not (my/ssh-workspace-app-live-p app)))
        (condition-case err
            (when (and (require 'egaf nil t) (egfx-available-p 'gpu (window-frame window)))
              (with-current-buffer buffer
                (set slot (egaf-mount :name (intern (format "my-ssh-workspace-%s" (car entry)))
                                      :buffer buffer :window window :width (window-body-width window t)
                                      :height (window-body-height window t) :backend 'gpu :key-mode 'emacs
                                      :render (nth 3 entry)))))
          (error (message "远程界面使用文字模式：%s" (error-message-string err))))))))

(defun my/ssh-workspace-schedule-graphics (&optional _frame)
  (unless (timerp my/ssh-workspace-mount-timer)
    (setq my/ssh-workspace-mount-timer
          (run-with-idle-timer 0.1 nil (lambda () (setq my/ssh-workspace-mount-timer nil)
                                        (my/ssh-workspace-sync-graphics))))))
(add-hook 'window-buffer-change-functions #'my/ssh-workspace-schedule-graphics)

(defun my/ssh-workspace-close-sidebar ()
  (interactive)
  (let ((window (get-buffer-window my/ssh-workspace-sidebar-buffer t)))
    (when (window-live-p window) (delete-window window))))

(defvar-local my/ssh-sidebar-mode-line-remap nil)
(defvar-local my/ssh-sidebar-mode-line-state nil)
(defun my/ssh-workspace-sync-sidebar-mode-line (&optional frame)
  "Match the sidebar's mode-line face to the adjacent content window."
  (let* ((frame (or frame (selected-frame)))
         (sidebar (and (frame-live-p frame)
                       (get-buffer-window my/ssh-workspace-sidebar-buffer frame))))
    (when (window-live-p sidebar)
      (let* ((edges (window-edges sidebar))
             (neighbor (window-at (nth 2 edges) (max (nth 1 edges) (- (nth 3 edges) 2)) frame))
             (selected (frame-selected-window frame))
             (state (cond ((eq selected sidebar) 'sidebar-selected)
                          ((eq selected neighbor) 'neighbor-selected)
                          (t 'inactive))))
        (with-current-buffer (window-buffer sidebar)
          (unless (eq state my/ssh-sidebar-mode-line-state)
            (when my/ssh-sidebar-mode-line-remap
              (face-remap-remove-relative my/ssh-sidebar-mode-line-remap))
            (setq my/ssh-sidebar-mode-line-state state
                  my/ssh-sidebar-mode-line-remap
                  (pcase state
                    ('sidebar-selected (face-remap-add-relative 'mode-line 'mode-line-inactive))
                    ('neighbor-selected (face-remap-add-relative 'mode-line-inactive 'mode-line))
                    (_ nil)))
            (force-mode-line-update)))))))
(add-hook 'window-selection-change-functions #'my/ssh-workspace-sync-sidebar-mode-line)
(add-hook 'window-size-change-functions #'my/ssh-workspace-sync-sidebar-mode-line)
(defvar my/ssh-workspace-sidebar-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map special-mode-map)
    (dolist (pair '(("a" . my/ssh-workspace-add-host) ("s" . my/ssh-workspace-choose-host)
                    ("w" . my/ssh-workspace-web) ("t" . my/ssh-workspace-terminal)
                    ("e" . my/ssh-workspace-select-session) ("n" . my/ssh-workspace-new-terminal)
                    ("c" . my/ssh-workspace-connect-ssh)
                    ("p" . my/ssh-workspace-test-connection)
                    ("f" . my/ssh-workspace-files) ("u" . my/ssh-workspace-upload)
                    ("d" . my/ssh-workspace-download) ("q" . my/ssh-workspace-close-sidebar)))
      (define-key map (kbd (car pair)) (cdr pair))) map))
(define-derived-mode my/ssh-workspace-sidebar-mode special-mode "远程导航"
  (setq-local truncate-lines t mode-line-format '("  远程工作台"))
  (display-line-numbers-mode -1))

(defun my/ssh-workspace ()
  "Open a host sidebar next to the current content window."
  (interactive)
  (let* ((hosts (my/ssh-config-hosts))
         (sidebar (get-buffer-create my/ssh-workspace-sidebar-buffer))
         (origin (selected-window)))
    (unless (member my/ssh-workspace-host hosts) (setq my/ssh-workspace-host (car hosts)))
    (unless (window-parameter origin 'window-side) (setq my/ssh-workspace-window origin))
    (with-current-buffer sidebar
      (unless (derived-mode-p 'my/ssh-workspace-sidebar-mode) (my/ssh-workspace-sidebar-mode))
      (let ((inhibit-read-only t)) (erase-buffer) (insert "远程工作台\n\na 添加  s 选择\nw Web  t 终端  f 文件\nu 上传  d 下载  q 关闭\n")))
    (display-buffer-in-side-window sidebar '((side . left) (slot . 0) (window-width . 34)))
    (my/ssh-workspace-sync-sidebar-mode-line)
    (my/ssh-workspace-web)
    (my/ssh-workspace-schedule-graphics)))

(global-set-key (kbd "C-c s s") #'my/ssh-workspace)
(provide 'init-ssh-workspace)
;;; init-ssh-workspace.el ends here
