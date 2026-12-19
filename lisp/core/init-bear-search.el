;;; init-bear-search.el --- 小熊主页内嵌搜索 -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(defvar my/bear-search-query "" "主页搜索框内容。")
(defvar my/bear-search-results nil "主页搜索结果。")
(defvar my/bear-search-selected 0 "当前选中的搜索结果。")
(defvar my/bear-search-timer nil "输入防抖计时器。")
(defvar my/bear-search-process nil "后台文件索引进程。")
(defvar my/bear-search-generation 0 "搜索序号，防止旧结果覆盖新结果。")
(defvar my/bear-search-status "" "后台搜索状态。")
(defconst my/bear-search-page-size 4 "每次绘制的结果数；不限制搜索总数。")
(defvar my/bear-search-last-wheel 0.0)

(defun my/bear-search-refresh ()
  "当小熊主页显示搜索面板时刷新它。"
  (when (and (my/bear-egaf-live-p) (get-buffer-window my/bear-buffer-name t))
    (egaf-refresh my/bear-egaf-app)))

(defun my/bear-search-stop ()
  "停止上一次异步搜索。"
  (when (timerp my/bear-search-timer) (cancel-timer my/bear-search-timer))
  (setq my/bear-search-timer nil)
  (when (process-live-p my/bear-search-process) (delete-process my/bear-search-process))
  (setq my/bear-search-process nil))

(defun my/bear-search-match-p (query label detail)
  "判断 QUERY 是否匹配 LABEL 或 DETAIL；支持独立后缀。"
  (let* ((q (downcase (string-trim query)))
         (text (downcase (concat (or label "") " " (or detail "")))))
    (cond ((string-empty-p q) t)
          ((string-match-p "\\`\\*?\\.[[:alnum:]_+-]+\\(?:\\.[[:alnum:]_+-]+\\)*\\'" q)
           (let ((suffix (if (string-prefix-p "*" q) (substring q 1) q)))
             (string-suffix-p suffix (downcase (or label "")))))
          (t (seq-every-p (lambda (word) (string-search word text))
                          (split-string q "[[:space:]]+" t))))))

(defun my/bear-search-item (kind label value &optional detail)
  "构造 KIND、LABEL、VALUE 和 DETAIL 表示的结果。"
  (list :kind kind :label label :value value :detail (or detail "")))

(defun my/bear-search-rank (item query)
  "按 QUERY 与结果 ITEM 的名称匹配程度排序。"
  (let ((name (downcase (plist-get item :label))) (q (downcase (string-trim query))))
    (cond ((string= name q) 0) ((string-prefix-p q name) 1)
          ((string-search q name) 2) (t 3))))

(defun my/bear-search-static (query)
  "在已有应用、缓冲区、文件、项目和命令中搜索 QUERY。"
  (require 'init-launcher)
  (let ((q (string-trim query)) (items nil) (seen (make-hash-table :test 'equal)))
    (cl-labels ((add (kind label value &optional detail)
                  (when (and (stringp label) (my/bear-search-match-p q label detail)
                             (not (gethash (cons kind value) seen)))
                    (puthash (cons kind value) t seen)
                    (push (my/bear-search-item kind label value detail) items))))
      (dolist (item '(("快捷键手册" . my/key-guide-open)
                      ("搜索快捷键" . my/key-guide-search)
                      ("中文内置命令" . my/command-zh-search)
                      ("所有快捷键" . my/key-guide-all-bindings)
                      ("搜索命令" . my/key-guide-all-commands)
                      ("远程文件 SSH" . my/ssh-remote-files)
                      ("远程终端 SSH" . my/ssh-remote-terminal)
                      ("表格工作台" . my/office-menu)
                      ("网页 Office" . my/office-web-open)))
        (add 'command (car item) (cdr item) "帮助"))
      (unless (string-empty-p q)
        (dolist (item (my/launcher-app-items))
          (add 'app (car item) (cdr item) (abbreviate-file-name (cdr item))))
        (dolist (item (my/launcher-buffers))
          (unless (eq (cdr item) (get-buffer my/bear-buffer-name))
            (add 'buffer (car item) (cdr item) "Emacs 缓冲区")))
        (dolist (item (my/launcher-projects))
          (add 'project (file-name-nondirectory (directory-file-name (cdr item)))
               (cdr item) (abbreviate-file-name (cdr item))))
        (dolist (path (append (and (boundp 'recentf-list) recentf-list)
                              my/launcher-fast-cache))
          (when (and (stringp path) (not (file-remote-p path)))
            (add 'file (file-name-nondirectory (directory-file-name path))
                 path (abbreviate-file-name path))))
        (dolist (name (my/launcher-commands))
          (when (my/bear-search-match-p q name nil)
            (add 'command name (intern name) "Emacs 命令"))))
      (setq items (nreverse items))
      (unless (string-empty-p q)
        (setq items (cl-stable-sort items #'< :key (lambda (item) (my/bear-search-rank item q)))))
      items)))

(defun my/bear-search-merge-files (query generation output)
  "把匹配 QUERY 的后台文件 OUTPUT 合并到 GENERATION 的结果。"
  (when (and (= generation my/bear-search-generation) (equal query my/bear-search-query))
    (let ((items (reverse my/bear-search-results)) (seen (make-hash-table :test 'equal)))
      (dolist (item items) (when (eq (plist-get item :kind) 'file)
                             (puthash (plist-get item :value) t seen)))
      (dolist (path (split-string output "\n" t))
        (unless (gethash path seen)
          (puthash path t seen)
          (push (my/bear-search-item
                 'file (file-name-nondirectory (directory-file-name path))
                 path (abbreviate-file-name path)) items)))
      (setq my/bear-search-results
            (cl-stable-sort (nreverse items) #'< :key (lambda (item) (my/bear-search-rank item query)))
            my/bear-search-selected (min my/bear-search-selected (max 0 (1- (length my/bear-search-results))))
            my/bear-search-status "")
      (my/bear-search-refresh))))

(defun my/bear-search-run (query generation)
  "执行 QUERY 对应 GENERATION 的异步搜索。"
  (when (and (= generation my/bear-search-generation) (equal query my/bear-search-query))
    (setq my/bear-search-timer nil
          my/bear-search-results (my/bear-search-static query)
          my/bear-search-selected 0 my/bear-search-status "")
    (my/bear-search-refresh)
    (when (and (>= (length (string-trim query)) 2)
               (eq system-type 'darwin)
               (file-readable-p (expand-file-name "scripts/launcher-search.py" user-emacs-directory)))
      (let ((output "") (helper (expand-file-name "scripts/launcher-search.py" user-emacs-directory)))
        (setq my/bear-search-status "正在搜索本机文件…")
        (condition-case err
            (setq my/bear-search-process
                  (make-process
                   :name "bear-inline-file-search" :buffer nil :noquery t
                   :command (list "/usr/bin/python3" helper "/" query "--all")
                   :filter (lambda (_process chunk) (setq output (concat output chunk)))
                   :sentinel (lambda (process _event)
                               (when (memq (process-status process) '(exit signal))
                                 (when (eq process my/bear-search-process)
                                   (setq my/bear-search-process nil)
                                   (if (and (eq (process-status process) 'exit)
                                            (zerop (process-exit-status process)))
                                       (my/bear-search-merge-files query generation output)
                                     (when (= generation my/bear-search-generation)
                                       (setq my/bear-search-status "本机文件搜索暂不可用")
                                       (my/bear-search-refresh))))))))
          (error (setq my/bear-search-status (format "文件搜索不可用：%s" (error-message-string err)))))
        (my/bear-search-refresh)))))

(defun my/bear-search-change (query)
  "在主页输入框更新 QUERY 并启动防抖搜索。"
  (cl-incf my/bear-search-generation)
  (my/bear-search-stop)
  (setq my/bear-search-query query my/bear-search-selected 0
        my/bear-search-results nil my/bear-search-status "搜索中…")
  (setq my/bear-search-timer
        (run-at-time 0.18 nil #'my/bear-search-run query my/bear-search-generation)))

(defun my/bear-search-start (&optional _event)
  "准备内嵌搜索索引及初始结果。"
  (require 'init-launcher)
  (my/launcher-apps)
  (my/launcher-fast-paths)
  (my/bear-search-watch-roots)
  (when (> (- (float-time) my/launcher-app-index-time) 300) (my/launcher-index-apps))
  (unless (or my/bear-search-results (timerp my/bear-search-timer))
    (my/bear-search-change my/bear-search-query)))

(defvar my/bear-search-watch-descriptors nil "主页搜索使用的文件变更监听。")
(defvar my/bear-search-sync-timer nil "合并连续文件变更的计时器。")

(defun my/bear-search-sync-results ()
  "重新查询当前主页内容，保留搜索输入。"
  (setq my/bear-search-sync-timer nil)
  (when (and (my/bear-egaf-live-p) (get-buffer-window my/bear-buffer-name t))
    (my/bear-search-change my/bear-search-query)))

(defun my/bear-search-files-changed (_event)
  "文件变化时使共享缓存失效，并合并刷新请求。"
  (setq my/launcher-fast-cache-time 0
        my/launcher-app-cache nil)
  (when (timerp my/bear-search-sync-timer)
    (cancel-timer my/bear-search-sync-timer))
  (setq my/bear-search-sync-timer
        (run-at-time 0.7 nil #'my/bear-search-sync-results)))

(defun my/bear-search-watch-roots ()
  "监听常用目录、其直接子目录和应用目录，更新共享搜索缓存。"
  (when (and (fboundp 'file-notify-add-watch) (null my/bear-search-watch-descriptors))
    (let ((roots (append my/launcher-fast-roots
                         (list "/Applications" "/System/Applications"
                               (expand-file-name "~/Applications"))))
          paths)
      (dolist (root roots)
        (when (and (file-directory-p root) (not (file-remote-p root)))
          (push root paths)
          (unless (member root '("/Applications" "/System/Applications"))
            (dolist (path (directory-files root t directory-files-no-dot-files-regexp t))
              (when (and (file-directory-p path) (not (file-symlink-p path))
                         (not (string-suffix-p ".app" path)))
                (push path paths))))))
      (dolist (path (delete-dups paths))
        (condition-case nil
            (push (file-notify-add-watch path '(change) #'my/bear-search-files-changed)
                  my/bear-search-watch-descriptors)
          (error nil))))))

(add-hook 'my/launcher-index-updated-hook #'my/bear-search-sync-results)

(defun my/bear-search-focus ()
  "在小熊主页聚焦内嵌搜索；非图形主页使用原启动器。"
  (interactive)
  (if (not (my/bear-egaf-live-p))
      (call-interactively #'my/launcher)
    (my/bear-egaf-select-tab 'search)
    (my/bear-search-start)
    (egaf-focus my/bear-egaf-app 'bear-search-input)))

(defun my/bear-search-send-to-raycast ()
  "Send the Bear search input to Raycast without changing the query."
  (interactive)
  (require 'init-launcher)
  (my/launcher-raycast-search my/bear-search-query))

(defun my/bear-search-move (direction)
  "按 DIRECTION 移动当前搜索结果。"
  (when my/bear-search-results
    (setq my/bear-search-selected
          (mod (+ my/bear-search-selected direction) (length my/bear-search-results)))
    (my/bear-search-refresh)))

(defun my/bear-search-execute (item)
  "打开或执行搜索结果 ITEM。"
  (unless item (user-error "没有可打开的搜索结果"))
  (my/bear-search-stop)
  (when (my/bear-egaf-live-p) (egaf-focus my/bear-egaf-app nil))
  (let ((value (plist-get item :value)))
    (pcase (plist-get item :kind)
      ('app (my/launcher-open-app value))
      ('file (find-file value))
      ('project (dired value))
      ('buffer (when (buffer-live-p value) (switch-to-buffer value)))
      ('command (when (commandp value) (call-interactively value))))))

(defun my/bear-search-reveal (item &optional package)
  "打开 ITEM 的所在目录；PACKAGE 非 nil 时打开应用包。"
  (let ((value (plist-get item :value)))
    (unless (and (stringp value) (memq (plist-get item :kind) '(app file project)))
      (user-error "当前结果没有本地位置"))
    (my/bear-search-stop)
    (when (my/bear-egaf-live-p) (egaf-focus my/bear-egaf-app nil))
    (dired (if (and package (eq (plist-get item :kind) 'app))
               (file-name-as-directory value)
             (file-name-directory (directory-file-name value))))))

(defun my/bear-search-open-right (item)
  "在右侧窗口打开文件、项目或缓冲区 ITEM。"
  (let ((kind (plist-get item :kind)) (value (plist-get item :value)))
    (unless (memq kind '(file project buffer)) (user-error "当前结果不支持分屏打开"))
    (my/bear-search-stop)
    (when (my/bear-egaf-live-p) (egaf-focus my/bear-egaf-app nil))
    (let ((window (or (window-in-direction 'right) (split-window-right))))
      (select-window window)
      (pcase kind
        ('buffer (when (buffer-live-p value) (switch-to-buffer value)))
        ('file (find-file value))
        ('project (dired value))))))

(defun my/bear-search-submit (_text)
  "打开当前选中的搜索结果。"
  (interactive)
  (my/bear-search-execute (nth my/bear-search-selected my/bear-search-results)))

(defun my/bear-search-editable-keys (original app action &optional arg)
  "仅在小熊搜索框将上下键用于结果选择，其余交给 ORIGINAL。"
  (if (and (eq app my/bear-egaf-app)
           (eq (egaf-app-focused-id app) 'bear-search-input)
           (not arg)
           (memq action '(up down)))
      (my/bear-search-move (if (eq action 'up) -1 1))
    (funcall original app action arg)))

(defun my/bear-search-selection-action (action &optional extend)
  "在聚焦的 Bear 搜索框执行 EGAF 选区 ACTION。"
  (unless (and (my/bear-egaf-live-p)
               (eq (egaf-app-focused-id my/bear-egaf-app) 'bear-search-input))
    (user-error "请先聚焦 Bear 搜索框"))
  (egaf--editable-handle-action my/bear-egaf-app action extend))

(defun my/bear-search-select-all ()
  "选中 Bear 搜索框的全部输入。"
  (interactive)
  (my/bear-search-selection-action 'select-all))

(defun my/bear-search-select-word ()
  "从光标向前选中搜索框中的一个词。"
  (interactive)
  (my/bear-search-selection-action 'word-right t))

(defun my/bear-search-select-to-start ()
  "从光标扩展选区到搜索框开头。"
  (interactive)
  (my/bear-search-selection-action 'home t))

(defun my/bear-search-select-to-end ()
  "从光标扩展选区到搜索框末尾。"
  (interactive)
  (my/bear-search-selection-action 'end t))

(defun my/bear-search-select-word-backward ()
  "从光标向后扩展选区一个词。"
  (interactive)
  (my/bear-search-selection-action 'word-left t))

(defun my/bear-search-select-word-forward ()
  "从光标向前扩展选区一个词。"
  (interactive)
  (my/bear-search-selection-action 'word-right t))

(defun my/bear-search-install-selection-keys ()
  "为 Bear 主页安装搜索框选区快捷键。"
  (when (boundp 'my/bear-mode-map)
    (dolist (binding '(("M-S-a" . my/bear-search-select-all)
                       ("M-A" . my/bear-search-select-all)
                       ("C-;" . my/bear-search-select-word)
                       ("M-S-p" . my/bear-search-select-to-start)
                       ("M-S-n" . my/bear-search-select-to-end)
                       ("M-S-b" . my/bear-search-select-word-backward)
                       ("M-S-f" . my/bear-search-select-word-forward)))
      (define-key my/bear-mode-map (kbd (car binding)) (cdr binding)))))

(my/bear-search-install-selection-keys)
(with-eval-after-load 'init-bear (my/bear-search-install-selection-keys))

(defun my/bear-search-row (item index)
  "将 ITEM 渲染为第 INDEX 个可点击搜索结果。"
  (let ((selected (= index my/bear-search-selected)) (candidate item))
    (egaf-hstack :width 'fill :height 34.0 :padding '(5 10) :gap 9.0 :align 'center
                 :bg (if selected "#303047" nil) :radius 6.0
                 :hover (list :bg "#303342")
                 :on-click (lambda (_event) (my/bear-search-execute candidate))
      (egaf-text (pcase (plist-get item :kind)
                   ('app "应用") ('file "文件") ('project "项目")
                   ('buffer "缓冲") (_ "命令"))
                 :size 10.0 :width 34.0 :color "#a9a6ba")
      (egaf-text (plist-get item :label) :size 12.0 :color "#f0edf5" :flex 1.0 :ellipsis t)
      (egaf-text (plist-get item :detail) :size 10.0 :width 220.0 :ellipsis t :color "#a29fb2"))))

(defun my/bear-search-panel (_width)
  "绘制主页中可直接输入和选择结果的搜索面板。"
  (egaf-vstack :width 'fill :padding '(16 18) :gap 8.0
               :bg "#191c25" :border "#303747" :border-width 1.0 :radius 16.0
    (egaf-hstack :width 'fill :justify 'between :align 'center
      (egaf-text "搜索与启动" :size 15.0 :weight 'bold :color "#eeeaf2")
      (egaf-text "应用 · 文件 · 项目 · 缓冲区 · 命令" :size 10.0 :color "#a9a6ba"))
    (egaf-editable :id 'bear-search-input :key 'bear-search-input
                   :width 'fill :height 42.0 :padding '(8 12) :size 13.0
                   :value my/bear-search-query :placeholder "搜索应用、文件、项目或命令…"
                   :color "#f0edf5" :caret-color "#83c8bb" :bg "#252837"
                   :border "#595270" :border-width 1.0 :radius 10.0
                   :on-focus #'my/bear-search-start
                   :on-change #'my/bear-search-change :on-submit #'my/bear-search-submit)
    (egaf-vstack :width 'fill :height 160.0 :gap 6.0
                 :on-wheel (lambda (event)
                             (let ((now (float-time)) (dy (or (plist-get event :dy) 0)))
                               (when (and (not (zerop dy)) (> (- now my/bear-search-last-wheel) 0.12))
                                 (setq my/bear-search-last-wheel now)
                                 (my/bear-search-move (if (< dy 0) 1 -1)))))
      (if my/bear-search-results
          (let* ((start (* my/bear-search-page-size (/ my/bear-search-selected my/bear-search-page-size)))
                 (end (min (length my/bear-search-results) (+ start my/bear-search-page-size))))
            (cl-loop for item in (seq-subseq my/bear-search-results start end)
                     for index from start collect (my/bear-search-row item index)))
        (egaf-text (if (string-empty-p my/bear-search-status)
                       "输入关键词搜索应用、文件和命令。"
                     my/bear-search-status)
                   :size 11.0 :color "#a9a6ba")))
    (egaf-hstack :width 'fill :height 32.0 :gap 6.0 :align 'center
    (when-let* ((item (nth my/bear-search-selected my/bear-search-results))
                (kind (plist-get item :kind)))
      (egaf-hstack :width 'fill :gap 6.0 :wrap t
        (when (memq kind '(file project buffer))
          (egaf-button "右侧分屏打开" :variant 'ghost :size 'xs
                       :on-click (lambda (_event) (my/bear-search-open-right item))))
        (when (memq kind '(file project app))
          (egaf-button "所在目录" :variant 'ghost :size 'xs
                       :on-click (lambda (_event) (my/bear-search-reveal item))))
        (when (eq kind 'app)
          (egaf-button "应用包内容" :variant 'ghost :size 'xs
                       :on-click (lambda (_event) (my/bear-search-reveal item t)))))))
    (egaf-hstack :width 'fill :justify 'between :align 'center
      (egaf-text (if (string-empty-p my/bear-search-status)
                     (format "↑↓ 选择 · 回车打开   %s" (if my/bear-search-results (format "%d / %d" (1+ my/bear-search-selected) (length my/bear-search-results)) ""))
                   my/bear-search-status)
                 :size 10.0 :color "#9390a4")
      (egaf-button "Raycast" :variant 'ghost :size 'xs
                   :on-click (lambda (_event)
                               (my/launcher-raycast-search my/bear-search-query))))))

(when (advice-member-p #'my/bear-search-scroll-selection 'my/bear-search-move)
  (advice-remove 'my/bear-search-move #'my/bear-search-scroll-selection))

(with-eval-after-load 'egaf
  (unless (advice-member-p #'my/bear-search-editable-keys 'egaf--editable-handle-action)
    (advice-add 'egaf--editable-handle-action :around #'my/bear-search-editable-keys)))
(with-eval-after-load 'init-launcher
  (define-key my/bear-mode-map (kbd "/") #'my/bear-search-focus)
  (define-key my/bear-mode-map (kbd "C-c C-r") #'my/bear-search-send-to-raycast))
(provide 'init-bear-search)
;;; init-bear-search.el ends here
