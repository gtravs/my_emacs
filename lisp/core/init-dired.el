;;; init-dired.el --- Dired 预览与文件管理 -*- lexical-binding: t -*-

;;; Commentary:

;; 交互约定：
;;   RET      复用已有代码窗口直接打开文件并生成标签；
;;            没有其他窗口时就地打开，不自动创建 C-c 2 式下方分屏
;;   C-o      复用代码窗口打开文件，标签栏多一个文件缓冲区（不新开窗口）
;;   C-o      在代码窗口打开文件并固定为标签（不再是临时预览）
;;   C-x C-d  选择目录（而不是查看目录内容）
;;   C-c 2/3  在当前窗口下方/右侧分屏打开当前目录
;;   C-c d d  选择任意目录并在右侧打开
;;   C-c d p  打开当前项目根目录
;;
;; 标签栏只在“真正的文件缓冲区”显示，临时预览的缓冲区不会出现在标签里。

;;; Code:

(require 'cl-lib)
(require 'dired)

(declare-function projectile-project-root "projectile" (&optional dir))

(setq dired-auto-revert-buffer t)

;; 非空表示从 Dired 临时查看的文件，编辑后自动保留为正式标签。
(defvar-local my/dired-preview-buffer nil)

(defun my/dired-refresh-tabs ()
  "刷新文件标签显示。"
  (force-mode-line-update t))

;; ===========================================================================
;; 打开目录：右侧 side window
;; ===========================================================================
(defun my/dired-directory (directory)
  "在右侧显示 DIRECTORY，空间不足时复用当前窗口。"
  (let* ((buffer (dired-noselect directory))
         (window (or (get-buffer-window buffer (selected-frame))
                     (display-buffer-in-side-window
                      buffer '((side . right) (slot . 0) (window-width . 0.4))))))
    (if (window-live-p window)
        (select-window window)
      (switch-to-buffer buffer))))

(defun my/dired-open-directory (directory)
  "选择任意 DIRECTORY 并在右侧打开。"
  (interactive (list (read-directory-name "打开目录: " default-directory nil t)))
  (my/dired-directory directory))

(defun my/dired-project-root ()
  "在右侧打开当前 Projectile 项目根目录。"
  (interactive)
  (let ((root (projectile-project-root)))
    (unless root (user-error "当前目录不属于 Projectile 项目"))
    (my/dired-directory root)))

;; ===========================================================================
;; 预览提升：编辑预览内容后变成正式文件标签
;; ===========================================================================
(defun my/dired-promote-preview (&rest _)
  "编辑预览时将它保留为普通文件标签。"
  (when my/dired-preview-buffer
    (setq my/dired-preview-buffer nil)
    (remove-hook 'after-change-functions #'my/dired-promote-preview t)
    (my/dired-refresh-tabs)))

;; ===========================================================================
;; 目录窗口按内容自适应高度
;; ===========================================================================
(defun my/dired-fit-window (window)
  "根据目录内容调整标记的下方 Dired WINDOW 的高度。"
  (when (and (window-live-p window)
             (window-parameter window 'my-dired-auto-fit)
             (with-current-buffer (window-buffer window) (derived-mode-p 'dired-mode)))
    (let* ((frame-height (frame-height (window-frame window)))
           (maximum (max 6 (floor (* frame-height 0.4)))))
      (condition-case nil
          (let ((fit-window-to-buffer-horizontally nil))
            (fit-window-to-buffer window maximum 6))
        (error nil)))))

(defun my/dired-fit-after-read ()
  "刷新目录后调整使用自动高度的窗口。"
  (dolist (window (get-buffer-window-list (current-buffer) nil t))
    (my/dired-fit-window window)))

(add-hook 'dired-after-readin-hook #'my/dired-fit-after-read)

;; ===========================================================================
;; 打开文件：优先复用已有代码窗口
;; ===========================================================================
(defun my/dired-file-matches-editor-p (file window)
  "判断 FILE 是否属于 WINDOW 正在编辑的目录或项目。"
  (let* ((editor-file (buffer-file-name (window-buffer window)))
         (editor-dir (and editor-file (file-name-directory editor-file)))
         (project (and editor-dir (project-current nil editor-dir)))
         (root (and project (project-root project))))
    (or (not editor-file)
        (and root (file-in-directory-p file root))
        (and editor-dir (file-in-directory-p file editor-dir)))))

(defun my/dired-open-file (preview &optional keep-old-tab)
  "在代码窗口打开文件；PREVIEW 非空时只临时查看新文件。
KEEP-OLD-TAB 非空时保留原文件在标签栏（C-o 用），否则让它让出标签位（RET 用）。
只复用已有窗口，绝不自动创建 C-c 2 式的下方分屏（GUI 与终端一致）：
没有其他可用窗口时，直接在当前窗口打开。"
  (let ((file (dired-get-file-for-visit))
        (origin (selected-window)))
    (if (file-directory-p file)
        (progn (dired-find-file) (my/dired-fit-window (selected-window)))
      (let* ((paired (window-parameter origin 'my-dired-editor-window))
             (target (if (and (window-live-p paired)
                              (eq (window-frame paired) (window-frame origin))
                              (not (eq paired origin))
                              (not (window-dedicated-p paired))
                              (my/dired-file-matches-editor-p file paired)
                              (not (with-current-buffer (window-buffer paired)
                                     (derived-mode-p 'dired-mode))))
                         paired
                       origin))
             (existing (get-file-buffer file)))
        (let ((buffer (find-file-noselect file)))
          (with-current-buffer buffer
            (cond
             ((not preview)
              (setq my/dired-preview-buffer nil)
              (remove-hook 'after-change-functions #'my/dired-promote-preview t))
             ((not existing)
              ;; 回车打开：文件是正常可编辑缓冲区，只是先不占标签，
              ;; 也不会因为编辑而自动“转正”（那是旧的预览语义，已去掉）。
              (setq my/dired-preview-buffer t))))
          (let ((previous (window-buffer target)))
            ;; switch-to-buffer 记录目标窗口的历史，供 tab-line 使用。
            (when (and (eq target origin) (window-dedicated-p target))
              (set-window-dedicated-p target nil))
            (with-selected-window target (switch-to-buffer buffer))
            (my/dired-refresh-tabs)
            ;; 回车是“复用窗口”：让原来的文件让出标签位（缓冲区保留，不丢内容），
            ;; 有未保存修改、或在其他窗口仍可见时不动它。
            (when (and (not keep-old-tab)
                       (not (eq previous buffer))
                       (buffer-live-p previous)
                       (buffer-file-name previous)
                       (not (buffer-modified-p previous))
                       (not (get-buffer-window previous t)))
              ;; RET 只在这个窗口移除原标签，buffer 本身继续保留。
              (set-window-prev-buffers target
                (assq-delete-all previous (window-prev-buffers target)))
              (set-window-next-buffers target
                (delq previous (window-next-buffers target))))))))))

(defun my/dired-preview-file ()
  "在代码窗口临时预览文件，保留目录窗口。"
  (interactive)
  (my/dired-open-file t))

(defun dired-open-in-best-window ()
  "复用已有代码窗口打开文件（C-o 之外的回车走这里）。"
  (interactive)
  (my/dired-open-file nil))

(defun my/dired-open-add-tab ()
  "复用代码窗口打开文件，并在标签栏多保留一个文件缓冲区（C-o 用）。
不会新开窗口，也不会让原文件的标签消失。"
  (interactive)
  (my/dired-open-file nil t))

(defun my/dired-open-in-new-window ()
  "在另一个新窗口打开当前文件；供 C-o 使用，保留当前 Dired 窗口。
优先从已有代码窗口分屏，空间不足时退回复用窗口。"
  (interactive)
  (let ((file (dired-get-file-for-visit)))
    (if (file-directory-p file)
        (progn (dired-find-file) (my/dired-fit-window (selected-window)))
      (let* ((buffer (find-file-noselect file))
             (origin (selected-window))
             (target (or (cl-find-if
                          (lambda (window)
                            (and (not (eq window origin))
                                 (not (window-dedicated-p window))
                                 (not (with-current-buffer (window-buffer window)
                                        (derived-mode-p 'dired-mode)))))
                          (window-list))
                         origin))
             (new (condition-case nil
                      (if (>= (window-total-width target) 90)
                          (split-window target nil 'right)
                        (split-window target nil 'below))
                    (error nil))))
        (with-current-buffer buffer
          (setq my/dired-preview-buffer nil)
          (remove-hook 'after-change-functions #'my/dired-promote-preview t))
        (if (window-live-p new)
            (progn (set-window-buffer new buffer)
                   (my/dired-refresh-tabs)
                   (select-window new))
          ;; 窗口太小无法分屏时，退回复用目标窗口
          (set-window-buffer target buffer)
          (my/dired-refresh-tabs)
          (select-window target))))))

;; RET 直接打开文件并生成标签，复用已有代码窗口（不自动分屏、不重复开窗）。
;; RET 复用已有代码窗口（不新开窗口）；C-o 才在另一个窗口打开。
(define-key dired-mode-map (kbd "RET") #'dired-open-in-best-window)
(define-key dired-mode-map (kbd "<return>") #'dired-open-in-best-window)
(define-key dired-mode-map (kbd "C-o") #'my/dired-open-add-tab)
(define-key dired-mode-map (kbd "C-c o") #'my/dired-open-add-tab)
;; F 新建空文件；+ 继续用于新建目录。
(define-key dired-mode-map (kbd "F") #'dired-create-empty-file)

;; ===========================================================================
;; 在当前窗口旁边分屏打开目录
;; ===========================================================================
(defun switch-to-dired-buffer ()
  "打开当前目录的 Dired。"
  (interactive)
  (dired default-directory))

(defun my/split-window-dired (side)
  "在当前窗口的 SIDE 分屏显示当前目录，并选中新的 Dired 窗口。
这样紧接着按 C-o 就能直接打开文件，不会因为焦点还在代码窗口而报错。"
  (let* ((directory default-directory)
         (editor (selected-window))
         (size (if (eq side 'below) (window-total-height) (window-total-width)))
         (amount (max 1 (floor (* size 0.4))))
         (window (condition-case nil
                     (if (eq side 'below)
                         (split-window-below (- amount))
                       (split-window-right (- amount)))
                   (error nil))))
    (unless window (user-error "当前窗口太小，无法分屏显示目录"))
    (set-window-buffer window (dired-noselect directory))
    (set-window-parameter window 'my-dired-editor-window editor)
    (select-window window)
    (when (eq side 'below)
      (set-window-parameter window 'my-dired-auto-fit t)
      (my/dired-fit-window window))))

(defun split-window-below-and-switch-to-dired ()
  "在下方分屏显示当前目录。"
  (interactive)
  (my/split-window-dired 'below))

(defun split-window-right-and-switch-to-dired ()
  "在右侧分屏显示当前目录。"
  (interactive)
  (my/split-window-dired 'right))

;; ===========================================================================
;; 全局按键
;; ===========================================================================
(global-set-key (kbd "C-c 2") #'split-window-below-and-switch-to-dired)
(global-set-key (kbd "C-c 3") #'split-window-right-and-switch-to-dired)
(global-set-key (kbd "C-x C-d") #'find-file)             ; 选目录就进入 Dired
(global-set-key (kbd "C-c d d") #'my/dired-open-directory)
(global-set-key (kbd "C-c d p") #'my/dired-project-root)
(global-set-key (kbd "C-c d b") #'bookmark-jump)

(provide 'init-dired)
;;; init-dired.el ends here
