;;; init-markdown.el --- Markdown 编辑与即时预览 -*- lexical-binding: t -*-

;;; Commentary:

;; Emacs 31 自带 markdown-ts-mode（Tree-sitter），优先使用；
;; 支持时启用 markdown-ts-appear-mode 即时标记显示。
;; ETAF 提供 Emacs 内阅读与并排实时预览。

;;; Code:

(require 'subr-x)

(when (and (>= emacs-major-version 31)
           (fboundp 'treesit-language-available-p)
           (treesit-language-available-p 'markdown)
           (treesit-language-available-p 'markdown-inline)
           (require 'markdown-ts-mode nil t))
  (add-to-list 'auto-mode-alist '("\\.md\\'" . markdown-ts-mode))
  (add-to-list 'auto-mode-alist '("\\.markdown\\'" . markdown-ts-mode))
  (add-hook 'markdown-ts-mode-hook
            (lambda ()
              (when (bound-and-true-p tree-sitter-mode) (tree-sitter-mode -1))
              (when (require 'markdown-ts-appear nil t)
                (markdown-ts-appear-mode 1)))))

(defun my/markdown-image-clipboard-p ()
  "当 macOS 剪贴板包含 PNG 或 TIFF 数据时返回非空。"
  (when (and (eq system-type 'darwin) (file-executable-p "/usr/bin/osascript"))
    (let ((default-directory temporary-file-directory))
      (with-temp-buffer
        (and (eq 0 (process-file "/usr/bin/osascript" nil t nil "-e" "clipboard info"))
             (progn (goto-char (point-min))
                    (re-search-forward "«class \\(?:PNGf\\|TIFF\\)»" nil t)))))))

(defun my/markdown-paste-image ()
  "将 macOS 剪贴板图片保存到文档同名 .assets 目录并插入链接。"
  (interactive)
  (unless (and buffer-file-name
               (string-match-p "\\.\\(?:md\\|markdown\\)\\'" (downcase buffer-file-name)))
    (user-error "请先将 Markdown 文档保存为文件"))
  (unless (eq system-type 'darwin) (user-error "剪贴板图片粘贴目前仅支持 macOS"))
  (unless (my/markdown-image-clipboard-p) (user-error "剪贴板中没有图片"))
  (let* ((script (expand-file-name "scripts/clipboard-image.swift" user-emacs-directory))
         (document-dir (file-name-directory buffer-file-name))
         (asset-name (concat (file-name-base buffer-file-name) ".assets"))
         (asset-dir (expand-file-name asset-name document-dir))
         (filename (format "image-%s-%06x.png" (format-time-string "%Y%m%d-%H%M%S") (random #x1000000)))
         (destination (expand-file-name filename asset-dir))
         (temporary (make-temp-file "emacs-markdown-image-" nil ".png"))
         (default-directory temporary-file-directory)
         (output (generate-new-buffer " *markdown-image-extract*")))
    (unwind-protect
        (progn
          (unless (and (file-readable-p script) (file-executable-p "/usr/bin/swift"))
            (user-error "缺少图片提取脚本或 macOS Swift 命令"))
          (let ((status (process-file "/usr/bin/swift" nil output nil script temporary)))
            (unless (and (eq status 0) (> (file-attribute-size (file-attributes temporary)) 0))
              (user-error "无法读取剪贴板图片：%s"
                          (with-current-buffer output (string-trim (buffer-string))))))
          (make-directory asset-dir t)
          ;; 不覆盖已有文件；远程 Markdown 也通过文件处理器写入。
          (copy-file temporary destination nil)
          (when (use-region-p) (delete-region (region-beginning) (region-end)))
          (insert (format "![图片](<%s/%s>)" asset-name filename))
          (message "图片已保存：%s" destination))
      (when (file-exists-p temporary) (delete-file temporary))
      (kill-buffer output))))

(defun my/markdown-paste-image-or-text (original &rest args)
  "Markdown 中粘贴图片；其他情况交给 ORIGINAL。"
  (if (and (or (derived-mode-p 'markdown-mode 'markdown-ts-mode 'gfm-mode)
               (and buffer-file-name
                    (string-match-p "\\.\\(?:md\\|markdown\\)\\'" (downcase buffer-file-name))))
           (not buffer-read-only)
           (my/markdown-image-clipboard-p))
      (my/markdown-paste-image)
    (apply original args)))

(with-eval-after-load 'cua-base
  (unless (advice-member-p #'my/markdown-paste-image-or-text 'cua-paste)
    (advice-add 'cua-paste :around #'my/markdown-paste-image-or-text)))
(global-set-key (kbd "C-c m i") #'my/markdown-paste-image)

;; Markdown 文件继续由编辑模式处理；首次显示时自动开启实时预览。
(use-package etaf-md
  :ensure t
  :commands (etaf-md-preview etaf-md-open))
(global-set-key (kbd "C-c m p") #'etaf-md-preview)
(global-set-key (kbd "C-c m r") #'etaf-md-open)

;; 在文件真正显示并选中后启动预览，避免在后台查找文件时改变窗口布局。
(defvar-local my/markdown-auto-preview-attempted nil
  "当前 Markdown 缓冲区是否已尝试过自动预览。")
(defun my/markdown-auto-preview-dispatch ()
  "首次选中本地 Markdown 文件时，在右侧显示实时预览。"
  (when (and buffer-file-name
             (not my/markdown-auto-preview-attempted)
             (not (minibufferp))
             (not (file-remote-p buffer-file-name))
             (string-match-p "\\.\\(?:md\\|markdown\\)\\'" (downcase buffer-file-name))
             (file-exists-p buffer-file-name))
    (setq my/markdown-auto-preview-attempted t)
    (let ((buffer (current-buffer)) (window (selected-window)))
      (run-at-time
       0 nil
       (lambda ()
         (when (buffer-live-p buffer)
           (if (and (window-live-p window) (eq (selected-window) window)
                    (eq (window-buffer window) buffer))
               (condition-case err
                   (with-selected-window window
                     (unless (and (fboundp 'etaf-md--find-preview-buffer)
                                  (let ((preview (etaf-md--find-preview-buffer
                                                  (etaf-md--canonical-file buffer-file-name))))
                                    (and preview (get-buffer-window preview t))))
                       (etaf-md-preview)))
                 (error (message "Markdown 自动预览未打开：%s" (error-message-string err))))
             (with-current-buffer buffer
               (setq my/markdown-auto-preview-attempted nil)))))))))
(add-hook 'post-command-hook #'my/markdown-auto-preview-dispatch)

;; 双栏预览与源码是一组：沿用现有温和/强制关闭的语义。
(defun my/markdown-visible-pair ()
  "若当前窗口属于可见 Markdown 双栏，返回 (SOURCE . SOURCE-WINDOW)。"
  (when (and (featurep 'etaf-md) (fboundp 'etaf-md--preview-buffer-p))
    (let* ((current (current-buffer))
           (preview-p (etaf-md--preview-buffer-p current))
           (source (if preview-p
                       (let* ((session (etaf-app-state current))
                              (buffer (plist-get session :source-buffer))
                              (file (plist-get session :file)))
                         (or (and (buffer-live-p buffer) buffer)
                             (and file (find-buffer-visiting file))))
                     (and buffer-file-name current)))
           (preview (and (buffer-live-p source)
                         (with-current-buffer source
                           (and buffer-file-name
                                (etaf-md--find-preview-buffer
                                 (etaf-md--canonical-file buffer-file-name))))))
           (frame (selected-frame))
           (source-window (and source (get-buffer-window source frame)))
           (preview-window (and preview (get-buffer-window preview frame))))
      (when (and (window-live-p source-window) (window-live-p preview-window)
                 (not (eq source-window preview-window))
                 (or (eq current source) (eq current preview)))
        (cons source source-window)))))

(defun my/markdown-workspace-cycle (original &rest args)
  "缓冲区切换时保存和恢复 Markdown 编辑窗口及其预览。"
  (let* ((pair (my/markdown-visible-pair))
         (editor (if pair (cdr pair) (selected-window)))
         (source (car-safe pair))
         (preview (and source (buffer-file-name source)
                       (etaf-md--find-preview-buffer
                        (etaf-md--canonical-file (buffer-file-name source)))))
         (view (and preview (get-buffer-window preview (window-frame editor)))))
    (when (and pair (window-live-p view) (not (eq view editor)))
      (let* ((edges (window-edges view))
             (editor-edges (window-edges editor))
             (side (cond ((>= (nth 0 edges) (nth 2 editor-edges)) 'right)
                         ((>= (nth 1 edges) (nth 3 editor-edges)) 'below)
                         (t nil)))
             (size (if (eq side 'below) (window-total-height view)
                     (window-total-width view))))
        (when side
          (set-window-parameter editor 'my-markdown-hidden-preview
                                (list :source source :preview preview :side side :size size))
          (when (eq (selected-window) view) (select-window editor))
          (delete-window view))))
    (unwind-protect
        (apply original args)
      (when (window-live-p editor)
        (my/markdown-workspace-restore editor)))))

(defun my/markdown-workspace-restore (editor)
  "当 EDITOR 再次显示 Markdown 时恢复该工作区的预览。"
  (let* ((state (window-parameter editor 'my-markdown-hidden-preview))
         (source (and state (window-buffer editor)))
         (file (and source (buffer-file-name source))))
    (when (and state file (not (file-remote-p file))
               (string-match-p "\\.\\(?:md\\|markdown\\)\\'" (downcase file)))
      (condition-case err
          (let ((old-preview (plist-get state :preview)))
            (if (and (eq source (plist-get state :source))
                     (buffer-live-p old-preview))
                (let* ((side (plist-get state :side))
                       (size (plist-get state :size))
                       (window (condition-case nil
                                   (split-window editor (- size) side)
                                 (error (split-window editor nil side)))))
                  (condition-case inner
                      (progn (set-window-parameter window 'etaf-md-preview-split t)
                             (set-window-buffer window old-preview))
                    (error (when (window-live-p window) (delete-window window))
                           (signal (car inner) (cdr inner)))))
              ;; 另一个 Markdown 标签使用其自己的预览与源文件关联。
              (with-selected-window editor
                (etaf-md--open-preview-split source)))
            (set-window-parameter editor 'my-markdown-hidden-preview nil))
        (error (message "Markdown 预览暂无法恢复：%s" (error-message-string err)))))))

(unless (advice-member-p #'my/markdown-workspace-cycle 'my/cycle-buffer)
  (advice-add 'my/cycle-buffer :around #'my/markdown-workspace-cycle))
(with-eval-after-load 'tab-line
  (dolist (command '(tab-line-switch-to-prev-tab tab-line-switch-to-next-tab))
    (unless (advice-member-p #'my/markdown-workspace-cycle command)
      (advice-add command :around #'my/markdown-workspace-cycle))))

(defun my/markdown-close-pair-soft (original &rest args)
  "温和关闭 Markdown 时同时关闭其预览；其他缓冲区调用 ORIGINAL。"
  (if-let* ((pair (my/markdown-visible-pair)))
      (let ((source (car pair)) (window (cdr pair)))
        (etaf-md--close-preview-split source)
        (when (window-live-p window)
          (with-selected-window window (apply original args))))
    (apply original args)))

(defun my/markdown-close-pair-hard (original &rest args)
  "强制关闭 Markdown 源文件时让 ETAF 收起其预览，保留保存确认。"
  (if-let* ((pair (my/markdown-visible-pair)))
      (with-selected-window (cdr pair) (apply original args))
    (apply original args)))

(unless (advice-member-p #'my/markdown-close-pair-soft 'my-ultimate-kill-buffer-and-window)
  (advice-add 'my-ultimate-kill-buffer-and-window :around #'my/markdown-close-pair-soft))
(unless (advice-member-p #'my/markdown-close-pair-hard 'my/kill-buffer-hard)
  (advice-add 'my/kill-buffer-hard :around #'my/markdown-close-pair-hard))

(provide 'init-markdown)
;;; init-markdown.el ends here
