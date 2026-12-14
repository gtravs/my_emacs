;;; init-markdown.el --- Markdown 编辑与即时预览 -*- lexical-binding: t -*-

;;; Commentary:

;; Emacs 31 自带 markdown-ts-mode（Tree-sitter），优先使用；
;; 支持时启用 markdown-ts-appear-mode 即时标记显示。
;; ETAF 提供 Emacs 内阅读与并排实时预览。

;;; Code:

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
