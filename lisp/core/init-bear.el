;;; init-bear.el --- 安静的空白工作区 -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'seq)

(defvar my/bear-buffer-name "*bear*" "空白工作区的缓冲区名。")
(defvar my/bear-timer nil "小熊可见时使用的动画计时器。")
(defvar my/bear-frame-number 0 "小熊当前的动画帧。")

(define-derived-mode my/bear-mode special-mode "Bear"
  "不显示编辑界面的空白工作区。"
  (setq-local cursor-type nil
              mode-line-format nil
              header-line-format nil
              show-trailing-whitespace nil)
  (display-line-numbers-mode -1))

(defun my/bear-svg (blink)
  "构造小熊图像；BLINK 非空时闭眼。"
  (require 'svg)
  (let ((svg (svg-create 180 155)))
    ;; 暖棕色身体和耳朵，透明背景与当前主题自然融合。
    (svg-ellipse svg 90 119 49 30 :fill "#80685f")
    (svg-circle svg 54 39 18 :fill "#80685f")
    (svg-circle svg 126 39 18 :fill "#80685f")
    (svg-circle svg 54 39 9 :fill "#b89486")
    (svg-circle svg 126 39 9 :fill "#b89486")
    (svg-ellipse svg 90 68 51 45 :fill "#957b6c")
    (svg-ellipse svg 90 91 23 17 :fill "#d2b9a6")
    (if blink
        (progn (svg-rectangle svg 64 68 10 2 :rx 1 :fill "#302c2e")
               (svg-rectangle svg 106 68 10 2 :rx 1 :fill "#302c2e"))
      (svg-circle svg 69 68 3 :fill "#302c2e")
      (svg-circle svg 111 68 3 :fill "#302c2e"))
    (svg-ellipse svg 90 86 5 3 :fill "#4a3733")
    (svg-rectangle svg 89 89 2 5 :fill "#4a3733")
    (svg-image svg :ascent 'center)))

(defun my/bear-draw ()
  "按照当前窗口大小绘制一只小熊。"
  (when-let* ((buffer (get-buffer my/bear-buffer-name)))
    (let* ((window (get-buffer-window buffer t))
           (frame (if window (window-frame window) (selected-frame)))
           (graphical (and (display-graphic-p frame) (image-type-available-p 'svg)))
           (width (if window (window-body-width window) 80))
           (height (if window (window-body-height window) 24))
           (art '("  ʕ •ᴥ• ʔ"))
           (art-width (if graphical (max 1 (/ 180 (max 1 (frame-char-width frame)))) 12))
           (art-height (if graphical (max 1 (/ 155 (max 1 (frame-char-height frame)))) (length art)))
           (left (max 0 (/ (- width art-width) 2)))
           (top (max 0 (/ (- height art-height) 2)))
           (inhibit-read-only t))
      (with-current-buffer buffer
        (erase-buffer)
        (insert (make-string top ?\n))
        (insert (make-string left ?\s))
        (if graphical
            (insert-image (my/bear-svg (= (mod my/bear-frame-number 6) 5)))
          (insert (propertize (car art) 'face 'font-lock-comment-face)))
        (insert "\n")
        (goto-char (point-min))
        (set-buffer-modified-p nil)))))

(defun my/bear-tick ()
  "可见时更新小熊；不可见时停止计时。"
  (if (get-buffer-window my/bear-buffer-name t)
      (progn (cl-incf my/bear-frame-number) (my/bear-draw))
    (when (timerp my/bear-timer) (cancel-timer my/bear-timer))
    (setq my/bear-timer nil)))

(defun my/bear-update-visibility (&optional _frame)
  "只在图形窗口显示小熊时运行动画。"
  (let ((window (get-buffer-window my/bear-buffer-name t)))
    (cond
     ((and window (display-graphic-p (window-frame window)))
      (unless (timerp my/bear-timer)
        (setq my/bear-timer (run-with-timer 2 2 #'my/bear-tick))))
     (my/bear-timer
      (cancel-timer my/bear-timer)
      (setq my/bear-timer nil)))))

(defun my/bear-window-size-changed (&optional _frame)
  "小熊可见时重新居中。"
  (when (get-buffer-window my/bear-buffer-name t)
    (my/bear-draw)))

(defun my/bear-buffer ()
  "返回小熊缓冲区。"
  (let ((buffer (get-buffer-create my/bear-buffer-name)))
    (with-current-buffer buffer
      (unless (derived-mode-p 'my/bear-mode) (my/bear-mode)))
    (my/bear-draw)
    buffer))

(defun my/bear-show ()
  "在当前窗口显示小熊。"
  (interactive)
  (switch-to-buffer (my/bear-buffer)))

(defun my/bear-initial-buffer ()
  "启动时若已有文件或目录则显示它，否则显示小熊。"
  (or (seq-find (lambda (buffer)
                  (with-current-buffer buffer
                    (or buffer-file-name (derived-mode-p 'dired-mode))))
                (buffer-list))
      (my/bear-buffer)))

(defun my/bear-after-file-close (window)
  "关闭最后一个文件后，在空闲的 WINDOW 显示小熊。"
  (when (and (window-live-p window)
             (one-window-p t)
             (not (seq-some #'buffer-file-name (buffer-list)))
             (memq (window-buffer window)
                   (delq nil (list (get-buffer "*scratch*")
                                   (get-buffer my/bear-buffer-name)))))
    (set-window-buffer window (my/bear-buffer))))

(add-hook 'window-buffer-change-functions #'my/bear-update-visibility)
(add-hook 'window-size-change-functions #'my/bear-window-size-changed)
(setq initial-buffer-choice #'my/bear-initial-buffer)
(provide 'init-bear)
;;; init-bear.el ends here
