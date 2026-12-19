;;; init-editing.el --- 编辑行为、窗口与通用快捷键 -*- lexical-binding: t -*-

;;; Commentary:

;; 这里放“所有模式通用”的编辑习惯：
;;   - 缩进 / 括号 / 选中替换等基础开关
;;   - 窗口缩放与切换、关闭缓冲区的快捷键
;;   - CUA 选择模式与系统剪贴板
;;   - 一些与具体语言无关的全局按键
;;
;; 语言相关的缩进放到 lisp/lang/，工具相关的按键放到 lisp/tools/。

;;; Code:

;; ===========================================================================
;; 基础开关
;; ===========================================================================
(require 'cua-base)
(require 'cua-rect)
(require 'scroll-bar)
(require 'seq)
(require 'cl-lib)

(repeat-mode 1)                     ; 连续按 C-c ^ ^ ^ 时不必反复按修饰键
(setq confirm-kill-emacs #'yes-or-no-p) ; 退出前确认，防误触
(electric-pair-mode 1)              ; 自动配对括号
(delete-selection-mode 1)           ; 选中文本后输入即替换
(column-number-mode 1)              ; 模式行显示列号
(global-auto-revert-mode 1)         ; 文件被外部修改时自动刷新
(global-so-long-mode 1)             ; 超长行（压缩后的 JS、日志）自动降级，避免卡死
(setq inhibit-startup-message t
      inhibit-startup-screen t
      initial-scratch-message nil) ; scratch 默认空白

;; 编程模式下辅助阅读
(add-hook 'prog-mode-hook #'show-paren-mode) ; 高亮匹配括号
(add-hook 'prog-mode-hook #'hs-minor-mode)   ; 代码折叠

;; 界面元素：菜单栏 / 工具栏关闭，图形界面下也关闭滚动条。
(menu-bar-mode -1)
(tool-bar-mode -1)
(when (display-graphic-p)
  (toggle-scroll-bar -1))

;; ===========================================================================
;; 窗口：C-c < > ^ v 连续缩放
;; ===========================================================================
(defvar my-window-repeat-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "<") 'shrink-window-horizontally)
    (define-key map (kbd ">") 'enlarge-window-horizontally)
    (define-key map (kbd "^") 'enlarge-window)
    (define-key map (kbd "v") 'shrink-window)
    map)
  "窗口缩放时的临时按键映射。")

(defun my-shrink-window-horizontally-repeat ()
  "缩小当前窗口宽度，并在 repeat-mode 下保持可重复。"
  (interactive)
  (shrink-window-horizontally 1)
  (set-transient-map my-window-repeat-map t))

(defun my-enlarge-window-horizontally-repeat ()
  "增大当前窗口宽度，并在 repeat-mode 下保持可重复。"
  (interactive)
  (enlarge-window-horizontally 1)
  (set-transient-map my-window-repeat-map t))

(defun my-enlarge-window-repeat ()
  "增大当前窗口高度，并在 repeat-mode 下保持可重复。"
  (interactive)
  (enlarge-window 1)
  (set-transient-map my-window-repeat-map t))

(defun my-shrink-window-repeat ()
  "缩小当前窗口高度，并在 repeat-mode 下保持可重复。"
  (interactive)
  (shrink-window 1)
  (set-transient-map my-window-repeat-map t))

(global-set-key (kbd "C-c <") #'my-shrink-window-horizontally-repeat)
(global-set-key (kbd "C-c >") #'my-enlarge-window-horizontally-repeat)
(global-set-key (kbd "C-c ^") #'my-enlarge-window-repeat)
(global-set-key (kbd "C-c v") #'my-shrink-window-repeat)

;; 方向键切窗口
(use-package windmove
  :ensure nil
  :bind (("C-<left>"  . windmove-left)
         ("C-<right>" . windmove-right)
         ("M-<up>"    . windmove-up)
         ("M-<down>"  . windmove-down)))

;; ===========================================================================
;; 分屏：新窗口优先显示另一个文件，避免两个窗口重复同一个文件
;; ===========================================================================
(defun my/other-file-buffer ()
  "返回最近使用的另一个文件缓冲区；没有则返回 nil。"
  (seq-find (lambda (buffer)
              (and (not (eq buffer (current-buffer)))
                   (buffer-file-name buffer)
                   (not (with-current-buffer buffer
                          (or (derived-mode-p 'dired-mode)
                              (bound-and-true-p my/dired-preview-buffer))))
                   (not (string-prefix-p " " (buffer-name buffer)))))
            (buffer-list)))

(defun my/split-window-right-other-file (&optional arg)
  "向右分屏；新窗口优先切到另一个文件（前缀参数则保持同一文件）。"
  (interactive "P")
  (let ((new (split-window-right (and arg (prefix-numeric-value arg))))
        (other (and (not arg) (my/other-file-buffer))))
    (when other
      (with-selected-window new (switch-to-buffer other)))
    new))

(defun my/split-window-below-other-file (&optional arg)
  "向下分屏；新窗口优先切到另一个文件（前缀参数则保持同一文件）。"
  (interactive "P")
  (let ((new (split-window-below (and arg (prefix-numeric-value arg))))
        (other (and (not arg) (my/other-file-buffer))))
    (when other
      (with-selected-window new (switch-to-buffer other)))
    new))

(defun my/split-clean-inherited-tab (frame-or-window)
  "清除新分屏首次切换时继承的标签；兼容 FRAME-OR-WINDOW。"
  (let ((windows (cond ((window-live-p frame-or-window) (list frame-or-window))
                       ((and (framep frame-or-window) (frame-live-p frame-or-window))
                        (window-list frame-or-window 'nomini)))))
    (dolist (window windows)
      (let ((origin (window-parameter window 'my/split-origin)))
        (when (and origin (not (eq origin (window-buffer window))))
          (set-window-prev-buffers
           window (seq-remove (lambda (entry) (eq (car entry) origin))
                              (window-prev-buffers window)))
          (set-window-parameter window 'tab-line-buffers nil)
          (set-window-parameter window 'my/split-origin nil))))))

(add-hook 'window-buffer-change-functions #'my/split-clean-inherited-tab)

(defun my/split-and-show-recent-buffer (side size)
  "在 SIDE 创建分屏并选中它，显示最近使用的其他缓冲区。"
  (let* ((original (current-buffer))
         (other (seq-find (lambda (buffer)
                            (and (not (eq buffer original))
                                 (not (string-prefix-p " " (buffer-name buffer)))
                                 (not (string-prefix-p "*空白*" (buffer-name buffer)))))
                          (buffer-list)))
         (window (if (eq side 'right)
                     (split-window-right size)
                   (split-window-below size))))
    (select-window window)
    (when (and (buffer-live-p other) (not (eq other original)))
      (switch-to-buffer other))
    ;; 分屏时临时继承的原缓冲区不是用户在新窗口打开的标签。
    (set-window-prev-buffers window nil)
    (set-window-next-buffers window nil)
    (set-window-parameter window 'tab-line-buffers nil)
    (when (eq (window-buffer window) original)
      (set-window-parameter window 'my/split-origin original))
    window))

(defun my/split-right-recent-buffer (&optional arg)
  "向右分屏并显示最近使用的其他缓冲区。"
  (interactive "P")
  (my/split-and-show-recent-buffer 'right (and arg (prefix-numeric-value arg))))

(defun my/split-below-recent-buffer (&optional arg)
  "向下分屏并显示最近使用的其他缓冲区。"
  (interactive "P")
  (my/split-and-show-recent-buffer 'below (and arg (prefix-numeric-value arg))))

(global-set-key (kbd "C-x 3") #'my/split-right-recent-buffer)
(global-set-key (kbd "C-x 2") #'my/split-below-recent-buffer)

(defun my/open-selected-in-split (value kind)
  "将选择的 VALUE 按 KIND 打开到指定分屏。"
  (let* ((key (read-char-choice "打开位置：2 下方  3 右侧  RET 当前窗口  q 取消：" '(?2 ?3 ?\r ?q)))
         (side (pcase key (?2 'below) (?3 'right))))
    (unless (eq key ?q)
      (let* ((existing (and side (window-in-direction side)))
             (new-window (and side (not existing)))
             (window (cond (existing existing)
                           ((eq side 'right) (split-window-right))
                           ((eq side 'below) (split-window-below))
                           (t (selected-window)))))
        (select-window window)
        (pcase kind
          ('file (find-file value))
          ('buffer (switch-to-buffer value)))
        (when new-window
          (set-window-prev-buffers window nil)
          (set-window-next-buffers window nil)
          (set-window-parameter window 'tab-line-buffers nil))))))

(defun my/find-file-in-selected-split (file)
  "先选择 FILE，再选择在当前、下方或右侧窗口打开。"
  (interactive (list (read-file-name "打开或新建文件：")))
  (my/open-selected-in-split file 'file))

(defun my/switch-buffer-in-selected-split (buffer)
  "先选择 BUFFER，再选择在当前、下方或右侧窗口打开。"
  (interactive (list (read-buffer "选择缓冲区：" (other-buffer (current-buffer) t) t)))
  (my/open-selected-in-split buffer 'buffer))

(global-set-key (kbd "C-c f") #'my/find-file-in-selected-split)
(global-set-key (kbd "C-c b RET") #'my/switch-buffer-in-selected-split)

;; ===========================================================================
;; 关闭缓冲区：C-q / C-S-q
;; ===========================================================================
(defun my-ultimate-kill-buffer-and-window ()
  "关闭当前缓冲区并保留当前窗口；未保存文件遵守正常确认。"
  (interactive)
  (kill-buffer (current-buffer)))

(defun my/window-file-tabs (window)
  "返回 WINDOW 文件标签栏中的活动文件缓冲区。"
  (when (window-live-p window)
    (with-selected-window window
      (let ((tabs (and (bound-and-true-p tab-line-mode)
                       (functionp tab-line-tabs-function)
                       (condition-case nil (funcall tab-line-tabs-function) (error nil)))))
        (delete-dups
         (seq-filter (lambda (buffer) (and (buffer-live-p buffer) (buffer-file-name buffer)))
                     (cons (window-buffer window) tabs)))))))

(defun my/file-tab-used-by-other-window-p (buffer window)
  "判断 BUFFER 是否显示在其他窗口，或属于其他窗口的文件标签。"
  (or (seq-some (lambda (other) (not (eq other window)))
                (get-buffer-window-list buffer nil t))
      (seq-some
       (lambda (frame)
         (seq-some (lambda (other)
                     (and (not (eq other window))
                          (memq buffer (my/window-file-tabs other))))
                   (window-list frame 'nomini)))
       (frame-list))))

(defun my/close-window-file-tabs (window)
  "保存 WINDOW 中的文件标签，关闭未在其他窗口显示的缓冲区。
保存或关闭被取消时返回 nil；其他窗口仍在使用的缓冲区保留。"
  (let ((buffers (seq-remove
                  (lambda (buffer) (my/file-tab-used-by-other-window-p buffer window))
                  (my/window-file-tabs window))))
    ;; 其他分屏正在使用的文件不保存、不关闭；先保存本组其余文件。
    (dolist (buffer buffers)
      (with-current-buffer buffer
        (when (buffer-modified-p) (save-buffer))))
    (cl-every
     (lambda (buffer)
       (or (not (buffer-live-p buffer))
           (my/file-tab-used-by-other-window-p buffer window)
           (kill-buffer buffer)))
     buffers)))

(defun my/kill-buffer-hard ()
  "保存并关闭当前窗口的文件标签和分屏；其他窗口使用的文件保留。"
  (interactive)
  (unless (and (fboundp 'my/dired-close-paired-windows)
               (my/dired-close-paired-windows))
    (let* ((buffer (current-buffer))
           (window (selected-window))
           (files (and (buffer-file-name buffer) (my/window-file-tabs window)))
           (process (and (null files) (get-buffer-process buffer))))
      (when (if files (my/close-window-file-tabs window) (kill-buffer buffer))
        (when (and process (process-live-p process))
          (delete-process process))
        (when (and (window-live-p window) (not (one-window-p t)))
          (delete-window window))))))

;; C-q：关闭当前缓冲区，保留当前窗口。
;; C-S-q：保存并关闭当前窗口的文件标签；C-c q 兼容终端。
(global-set-key (kbd "C-q") #'my-ultimate-kill-buffer-and-window)
(global-set-key (kbd "C-S-q") #'my/kill-buffer-hard)
(global-set-key (kbd "C-c q") #'my/kill-buffer-hard)

;; Hexl 自带的 C-q 优先于全局绑定；保留原功能到 C-c C-q。
(with-eval-after-load 'hexl
  (define-key hexl-mode-map (kbd "C-q") #'my-ultimate-kill-buffer-and-window)
  (define-key hexl-mode-map (kbd "C-c C-q") #'hexl-quoted-insert))

;; 只重新执行指定模块；重新加载 init.el 的 require 不会刷新已加载模块。
(defun my/reload-config-module (file)
  "重新加载配置模块 FILE；若文件在缓冲区中修改过，先询问是否保存。"
  (interactive
   (list (let* ((root (expand-file-name "lisp/" my/emacs-dir))
                (current buffer-file-name)
                (default (if (and current (file-in-directory-p current root)
                                  (string-suffix-p ".el" current))
                             current
                           (expand-file-name "core/init-editing.el" root))))
           (read-file-name "重载配置模块: " (file-name-directory default)
                           default t (file-name-nondirectory default)))))
  (let ((buffer (find-buffer-visiting file)))
    (when (and buffer (buffer-modified-p buffer))
      (unless (yes-or-no-p (format "保存 %s 后重载？" (buffer-name buffer)))
        (user-error "已取消重载"))
      (with-current-buffer buffer (save-buffer)))
    (load-file file)
    (message "配置模块已重载: %s" (file-name-nondirectory file))))

(global-set-key (kbd "C-c r") #'my/reload-config-module)

(defun my/reload-config-modules ()
  "选择多个配置模块并依次重载。"
  (interactive)
  (let* ((root (expand-file-name "lisp/" my/emacs-dir))
         (files (directory-files-recursively root "\\.el\\'"))
         (names (mapcar (lambda (file) (file-relative-name file root)) files))
         (chosen (completing-read-multiple
                  "重载模块（逗号分隔，RET 确认）: " names nil t))
         (selected (mapcar (lambda (name) (expand-file-name name root)) chosen)))
    (unless selected (user-error "没有选择模块"))
    ;; 所有修改过的缓冲区先确认保存，避免部分模块已加载后再取消。
    (dolist (file selected)
      (let ((buffer (find-buffer-visiting file)))
        (when (and buffer (buffer-modified-p buffer))
          (unless (yes-or-no-p (format "保存 %s 后重载？" (buffer-name buffer)))
            (user-error "已取消重载"))
          (with-current-buffer buffer (save-buffer)))))
    (let ((count 0))
      (dolist (file selected)
        (condition-case err
            (progn (load-file file) (setq count (1+ count)))
          (error (user-error "已重载 %d 个模块；%s 失败：%s"
                             count (file-relative-name file root)
                             (error-message-string err)))))
      (message "已重载 %d 个配置模块" count))))

(defun my/reload-config (batch)
  "重载单个配置模块；使用前缀参数 BATCH 重载多个模块。"
  (interactive "P")
  (call-interactively (if batch #'my/reload-config-modules
                        #'my/reload-config-module)))

(global-set-key (kbd "C-c r") #'my/reload-config)

;; ===========================================================================
;; CUA：矩形编辑与系统剪贴板
;; ===========================================================================
(cua-selection-mode 1)  ; CUA 选择模式（含矩形编辑）

(defun my-cua-smart-paste ()
  "CUA 矩形模式下按矩形粘贴，其余情况普通粘贴。"
  (interactive)
  (if (and cua-mode (cua-rectangle-mark-mode))
      (let ((text (if (fboundp 'ns-get-pasteboard)
                      (ns-get-pasteboard)
                    (current-kill 0))))
        (string-insert-rectangle (region-beginning) (region-end) text)
        (cua--deactivate-rectangle))
    (cua-paste)))

(define-key cua-global-keymap (kbd "s-v") #'my-cua-smart-paste)

(setq select-enable-clipboard t)

;; 终端模式下 M-w 同时写入系统剪贴板（GUI 模式 Emacs 已自动同步）。
(defun my/kill-ring-save (orig-fun beg end &optional region)
  "终端环境下把选区同步到 pbcopy，再执行原始的 `kill-ring-save'。"
  (unless (display-graphic-p)
    (let ((inhibit-message t))
      (shell-command-on-region beg end "pbcopy")))
  (funcall orig-fun beg end region))

(advice-add 'kill-ring-save :around #'my/kill-ring-save)

;; ===========================================================================
;; 常用全局按键
;; ===========================================================================
(defvar my/buffer-cycle-order nil
  "直接切换缓冲区时使用的稳定顺序。")

(defun my/cycle-buffer (direction)
  "按 DIRECTION 在已有的普通缓冲区间循环。"
  (let* ((available (seq-filter
                     (lambda (buffer)
                       (let ((name (buffer-name buffer)))
                         (and name (not (string-prefix-p " " name))
                              (not (and (boundp 'my/ssh-workspace-sidebar-buffer)
                                        (equal name my/ssh-workspace-sidebar-buffer)))
                              (not (minibufferp buffer))
                              ;; 预览属于 Markdown 工作区，不作为独立切换目标。
                              (not (and (fboundp 'etaf-md--preview-buffer-p)
                                        (etaf-md--preview-buffer-p buffer))))))
                     (buffer-list)))
         ;; 所有浏览器页面共享缓冲区循环中的一个位置；当前页面优先，
         ;; 离开浏览器后则保留最近访问的页面。
         (browser (if (derived-mode-p 'egfx-browser-mode)
                      (current-buffer)
                    (seq-find (lambda (buffer)
                                (with-current-buffer buffer
                                  (derived-mode-p 'egfx-browser-mode)))
                              available)))
         (available (if browser
                        (seq-filter (lambda (buffer)
                                      (or (eq buffer browser)
                                          (not (with-current-buffer buffer
                                                 (derived-mode-p 'egfx-browser-mode)))))
                                    available)
                      available))
         ;; 文件标签属于当前编辑工作区，像浏览器标签一样只占一个位置。
         (window (selected-window))
         (tabs (when (and (bound-and-true-p tab-line-mode)
                          (functionp tab-line-tabs-function))
                 (seq-filter #'buffer-live-p (funcall tab-line-tabs-function))))
         (group (if (and (buffer-file-name) (memq (current-buffer) tabs))
                    tabs
                  (seq-filter #'buffer-live-p
                              (window-parameter window 'my-cycle-file-group))))
         (_ (when group (set-window-parameter window 'my-cycle-file-group group)))
         (representative (if (memq (current-buffer) group) (current-buffer)
                           (seq-find (lambda (buffer) (memq buffer group)) available)))
         (available (if representative
                        (seq-filter (lambda (buffer)
                                      (or (eq buffer representative) (not (memq buffer group))))
                                    available)
                      available))
         (old (seq-filter (lambda (buffer) (memq buffer available))
                          my/buffer-cycle-order)))
    (setq my/buffer-cycle-order
          (append old (seq-remove (lambda (buffer) (memq buffer old)) available)))
    (let* ((current (current-buffer))
           (index (seq-position my/buffer-cycle-order current))
           (count (length my/buffer-cycle-order)))
      (when (> count 0)
        (let* ((window (selected-window))
               (target (nth (if index (mod (+ index direction) count) 0)
                            my/buffer-cycle-order))
               (tabs (when (and (bound-and-true-p tab-line-mode)
                                (functionp tab-line-tabs-function))
                       (funcall tab-line-tabs-function))))
          ;; 其他窗口正在显示的文件仅作临时查看，不自动成为本窗口的标签。
          (when (and (buffer-file-name target)
                     (not (memq target tabs))
                     (seq-some (lambda (other) (not (eq other window)))
                               (get-buffer-window-list target nil t)))
            (set-window-parameter
             window 'my-cycle-temporary-buffers
             (cons target (delq target (window-parameter window 'my-cycle-temporary-buffers)))))
          (switch-to-buffer target)
          (when (fboundp 'my/dired-sync-paired-directory)
            (my/dired-sync-paired-directory window)))))))

(defun my/cycle-buffer-next ()
  "直接切换到下一个缓冲区。"
  (interactive)
  (my/cycle-buffer 1))

(defun my/cycle-buffer-previous ()
  "直接切换到上一个缓冲区。"
  (interactive)
  (my/cycle-buffer -1))

(global-set-key (kbd "C-<tab>") #'my/cycle-buffer-next)
(global-set-key (kbd "C-S-<tab>") #'my/cycle-buffer-previous)
(global-set-key (kbd "<backtab>") #'tab-line-switch-to-prev-tab)

;; S-Tab 固定用于文件标签切换；任何主模式若用缩进/反缩进命令占用它，
;; 在该模式生效时恢复。只处理缩进类命令，不干预浏览器、编译等专门绑定。
(defun my/backtab-indent-command-p (command)
  "Return non-nil when COMMAND is an indentation or dedent command."
  (and (symbolp command)
       (string-match-p "\\(?:indent\\|dedent\\)" (symbol-name command))))

(defun my/keep-backtab-for-file-tabs ()
  "确保 `<backtab>' 用于文件标签切换，而不是当前主模式的缩进命令。"
  (let ((command (key-binding (kbd "<backtab>"))))
    (when (and (my/backtab-indent-command-p command)
               (not (eq command #'tab-line-switch-to-prev-tab)))
      (local-set-key (kbd "<backtab>") #'tab-line-switch-to-prev-tab))))

(add-hook 'after-change-major-mode-hook #'my/keep-backtab-for-file-tabs)

;; Ghostty/tmux 使用专用终端序列区分 Tab 的修饰键。
;; 只影响明确编码的序列，不改变普通 Tab 或 C-i。
(defun my/setup-terminal-tab-keys ()
  "设置终端中带修饰键的 Tab 输入序列。"
  (define-key input-decode-map "\e[9001~" [C-tab])
  (define-key input-decode-map "\e[9002~" [C-S-tab])
  (define-key input-decode-map "\e[9003~" [C-M-tab])
  (define-key input-decode-map "\e[9011~" [my-tty-select-sentence])
  (define-key input-decode-map "\e[9012~" [my-tty-select-line-end])
  (define-key input-decode-map "\e[9013~" [my-tty-select-previous-line])
  (define-key input-decode-map "\e[9014~" [my-tty-select-next-line]))

;; 只绑定终端的专用事件；GUI 原有 Shift 选择行为不变。
(defun my/tty-select-move (movement)
  "从选区起点调用 MOVEMENT，重复使用时继续扩展选区。"
  (unless (region-active-p) (push-mark (point) t t))
  (funcall movement)
  (setq deactivate-mark nil))

(defun my/tty-select-sentence ()
  "选中至句末。"
  (interactive)
  (my/tty-select-move #'forward-sentence))

(defun my/tty-select-line-end ()
  "选中至行末。"
  (interactive)
  (my/tty-select-move (lambda () (move-end-of-line 1))))

(defun my/tty-select-previous-line ()
  "向上一行扩展选区。"
  (interactive)
  (my/tty-select-move #'previous-line))

(defun my/tty-select-next-line ()
  "向下一行扩展选区。"
  (interactive)
  (my/tty-select-move #'next-line))

(global-set-key [my-tty-select-sentence] #'my/tty-select-sentence)
(global-set-key [my-tty-select-line-end] #'my/tty-select-line-end)
(global-set-key [my-tty-select-previous-line] #'my/tty-select-previous-line)
(global-set-key [my-tty-select-next-line] #'my/tty-select-next-line)
;; GUI 也可用 M-Shift-P/N 按行扩展选区。
(global-set-key (kbd "M-S-p") #'my/tty-select-previous-line)
(global-set-key (kbd "M-S-n") #'my/tty-select-next-line)
(global-set-key (kbd "M-P") #'my/tty-select-previous-line)
(global-set-key (kbd "M-N") #'my/tty-select-next-line)

(my/setup-terminal-tab-keys)
(add-hook 'tty-setup-hook #'my/setup-terminal-tab-keys)
(global-set-key (kbd "C-c c")   #'compile)           ; 编译
(global-set-key (kbd "C-;")     #'mark-word)         ; 选中一个词
(global-set-key (kbd "C-S-<backspace>") #'kill-whole-line) ; 删除整行（含换行）
(global-unset-key (kbd "M-S-@"))
(global-set-key (kbd "C-=") #'text-scale-increase)
(global-set-key (kbd "C--") #'text-scale-decrease)
(put 'scroll-left 'disabled nil)

;; ===========================================================================
;; 整行删除 / 按内容删行
;; ===========================================================================
;; C-S-<backspace> 已绑定 kill-whole-line（删除当前整行，含换行）。
(defun my/kill-whole-line-or-region (&optional arg)
  "删除整行：有选区时删除选区覆盖的所有整行，否则删除当前行。
带前缀参数 ARG 时删除从当前行开始的 ARG 行。"
  (interactive "p")
  (if (use-region-p)
      (let* ((beg (save-excursion
                    (goto-char (region-beginning))
                    (line-beginning-position)))
             (end (save-excursion
                    (goto-char (region-end))
                    ;; 选区终点正好落在下一行行首：下界就是该位置，
                    ;; 前一行的换行已经包含在范围内，不要再 +1。
                    (if (and (> (region-end) (region-beginning))
                             (= (region-end) (line-beginning-position)))
                        (point)
                      ;; 否则取本行行尾，并连同行尾换行一起删。
                      (min (1+ (line-end-position)) (point-max))))))
        (kill-region beg end))
    (kill-whole-line arg)))

(defun my/flush-lines-region-or-buffer (regexp)
  "删除匹配 REGEXP 的整行；有选区时只处理选区，否则处理整个缓冲区。"
  (interactive (list (read-regexp "删除匹配行（正则）: ")))
  (let ((beg (if (use-region-p) (region-beginning) (point-min)))
        (end (if (use-region-p) (region-end) (point-max))))
    (flush-lines regexp beg end t)))

(defun my/keep-lines-region-or-buffer (regexp)
  "只保留匹配 REGEXP 的整行，其余行删除；有选区时只处理选区，否则整个缓冲区。"
  (interactive (list (read-regexp "只保留匹配行（正则）: ")))
  (let ((beg (if (use-region-p) (region-beginning) (point-min)))
        (end (if (use-region-p) (region-end) (point-max))))
    (keep-lines regexp beg end t)))

(global-set-key (kbd "C-c k") #'my/kill-whole-line-or-region)    ; 删除整行（选区=多行）
(global-set-key (kbd "C-c F") #'my/flush-lines-region-or-buffer) ; 按内容删行
(global-set-key (kbd "C-c K") #'my/keep-lines-region-or-buffer)  ; 按内容删掉不匹配的行

;; ===========================================================================
;; which-key：内置，改为手动触发，避免打断输入
;; ===========================================================================
(use-package which-key
  :ensure nil
  :config
  (which-key-mode -1)
  :bind (("C-c h k" . which-key-show-top-level)
         ("C-c h p" . which-key-show-major-mode)
         ("C-c h w" . which-key-show-full-hierarchy)))

;; ===========================================================================
;; 跳转结果显示
;; ===========================================================================
(use-package xref
  :ensure nil
  :config
  (setq xref-show-definitions-function #'xref-show-definitions-completing-read))

;;; Whole-buffer replacements and line duplication -*- lexical-binding: t; -*-
(defun my/query-replace-buffer-or-region (&optional arg)
  "Query replace in the active region, or from the beginning of the buffer."
  (interactive "*P")
  (unless (use-region-p) (goto-char (point-min)))
  (let ((current-prefix-arg arg)) (call-interactively #'query-replace)))

(defun my/query-replace-regexp-buffer-or-region (&optional arg)
  "Query replace regexp in the active region, or from the beginning."
  (interactive "*P")
  (unless (use-region-p) (goto-char (point-min)))
  (let ((current-prefix-arg arg)) (call-interactively #'query-replace-regexp)))

(global-set-key (kbd "M-%") #'my/query-replace-buffer-or-region)
(global-set-key (kbd "C-M-%") #'my/query-replace-regexp-buffer-or-region)
(global-set-key (kbd "M-S-%") #'my/query-replace-regexp-buffer-or-region)
(defun my/duplicate-lines-below (&optional count)
  "Duplicate the current line or lines touched by the region below them COUNT times."
  (interactive "*p")
  (setq count (or count 1))
  (when (> count 0)
    (cond
     ((bound-and-true-p rectangle-mark-mode) (duplicate-dwim count))
     ((not (use-region-p)) (duplicate-line count))
     (t
      (let* ((start (save-excursion (goto-char (region-beginning)) (line-beginning-position)))
             (finish (save-excursion
                       (goto-char (region-end))
                       (unless (and (> (point) start) (bolp)) (forward-line 1))
                       (point)))
             (text (buffer-substring start finish))
             (ends-with-newline (and (> (length text) 0)
                                     (eq (aref text (1- (length text))) ?\n))))
        (save-excursion
          (goto-char finish)
          (dotimes (_ count)
            (unless ends-with-newline (insert "\n"))
            (insert text)))
        (setq deactivate-mark nil))))))

(global-set-key (kbd "C-c d l") #'my/duplicate-lines-below)

;; 中文快捷键手册和当前环境的动态命令查询。
(defconst my/key-guide-file (expand-file-name "docs/快捷键手册.md" my/emacs-dir)
  "个人 Emacs 中文快捷键手册。")
(defun my/key-guide-open ()
  "打开个人中文快捷键手册。"
  (interactive)
  (unless (file-readable-p my/key-guide-file)
    (user-error "找不到快捷键手册：%s" my/key-guide-file))
  (find-file my/key-guide-file))
(defun my/key-guide-search ()
  "打开中文快捷键手册并搜索。"
  (interactive)
  (my/key-guide-open)
  (call-interactively (if (fboundp 'consult-line) #'consult-line #'isearch-forward)))
(defun my/key-guide-all-bindings ()
  "列出当前缓冲区生效的所有快捷键。"
  (interactive)
  (call-interactively #'describe-bindings))
(defun my/key-guide-all-commands ()
  "搜索当前 Emacs 已知的全部命令，包括内置与插件命令。"
  (interactive)
  (call-interactively #'apropos-command))
(global-set-key (kbd "C-c h h") #'my/key-guide-open)
(global-set-key (kbd "C-c h s") #'my/key-guide-search)
(global-set-key (kbd "C-c h a") #'my/key-guide-all-bindings)
(global-set-key (kbd "C-c h c") #'my/key-guide-all-commands)

(provide 'init-editing)
;;; init-editing.el ends here
