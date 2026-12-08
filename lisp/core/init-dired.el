;;; init-dired.el --- Dired 预览与文件管理 -*- lexical-binding: t -*-

;;; Commentary:

;; 交互约定：
;;   RET      在“代码窗口”临时预览文件（右侧/下方），目录窗口保持不动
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
    (when (fboundp 'centaur-tabs-buffer-update-groups)
      (centaur-tabs-buffer-update-groups))))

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
(defun my/dired-open-file (preview)
  "在代码窗口打开文件；PREVIEW 非空时只临时查看新文件。"
  (let ((file (dired-get-file-for-visit))
        (origin (selected-window)))
    (if (file-directory-p file)
        (progn (dired-find-file) (my/dired-fit-window (selected-window)))
      (let* ((target (or (cl-find-if
                          (lambda (window)
                            (and (not (eq window origin))
                                 (not (window-dedicated-p window))
                                 (not (with-current-buffer (window-buffer window)
                                        (derived-mode-p 'dired-mode)))))
                          (window-list))
                         (condition-case nil
                             (let* ((height (window-total-height origin))
                                    (lower (split-window-below (- (max 1 (floor (* height 0.4)))))))
                               (set-window-buffer lower (window-buffer origin))
                               (set-window-parameter lower 'my-dired-auto-fit t)
                               (my/dired-fit-window lower)
                               (select-window lower)
                               origin)
                           (error nil))))
             (existing (get-file-buffer file)))
        (unless target (user-error "没有可用的代码窗口；请扩大窗口后重试"))
        (let ((buffer (find-file-noselect file)))
          (with-current-buffer buffer
            (cond
             ((not preview)
              (setq my/dired-preview-buffer nil)
              (remove-hook 'after-change-functions #'my/dired-promote-preview t))
             ((not existing)
              (setq my/dired-preview-buffer t)
              (add-hook 'after-change-functions #'my/dired-promote-preview nil t))))
          (set-window-buffer target buffer)
          (when (fboundp 'centaur-tabs-buffer-update-groups)
            (with-selected-window target (centaur-tabs-buffer-update-groups))))))))

(defun my/dired-preview-file ()
  "在代码窗口临时预览文件，保留目录窗口。"
  (interactive)
  (my/dired-open-file t))

(defun dired-open-in-best-window ()
  "在代码窗口打开文件并将其保留为标签。"
  (interactive)
  (my/dired-open-file nil))

(define-key dired-mode-map (kbd "RET") #'my/dired-preview-file)
(define-key dired-mode-map (kbd "<return>") #'my/dired-preview-file)
(define-key dired-mode-map (kbd "C-o") #'dired-open-in-best-window)
(define-key dired-mode-map (kbd "C-c o") #'dired-open-in-best-window)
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
  "在当前窗口的 SIDE 分屏显示当前目录，焦点留在原窗口。"
  (let* ((directory default-directory)
         (size (if (eq side 'below) (window-total-height) (window-total-width)))
         (amount (max 1 (floor (* size 0.4))))
         (window (condition-case nil
                     (if (eq side 'below)
                         (split-window-below (- amount))
                       (split-window-right (- amount)))
                   (error nil))))
    (unless window (user-error "当前窗口太小，无法分屏显示目录"))
    (set-window-buffer window (dired-noselect directory))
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
