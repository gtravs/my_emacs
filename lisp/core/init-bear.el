;;; init-bear.el --- 小熊时钟与休息角落 -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'seq)
(require 'button)

(defvar my/bear-buffer-name "*bear*" "小熊欢迎页缓冲区名。")
(defvar my/bear-timer nil "欢迎页可见时的刷新计时器。")
(defvar my/bear-frame-number 0 "小熊动画帧。")
(defvar my/muyu-buffer-name "*木鱼*" "木鱼缓冲区名。")
(defvar my/muyu-count 0 "本次 Emacs 会话中敲木鱼的次数。")
(defvar my/muyu-sound-process nil "正在播放的木鱼声音进程。")
(defvar my/bear-assets-directory
  (expand-file-name "assets/" (file-name-directory (or load-file-name buffer-file-name)))
  "欢迎页资源目录。")

(defvar my/bear-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map special-mode-map)
    (define-key map (kbd "s") #'my/bear-snake)
    (define-key map (kbd "t") #'my/bear-tetris)
    (define-key map (kbd "m") #'my/muyu-open)
    (define-key map (kbd "r") #'my/bear-random-game)
    map)
  "小熊欢迎页快捷键。")

;; 重载时旧 mode map 仍存在，重新设置快捷键使当前会话立即生效。
(define-key my/bear-mode-map (kbd "s") #'my/bear-snake)
(define-key my/bear-mode-map (kbd "t") #'my/bear-tetris)
(define-key my/bear-mode-map (kbd "m") #'my/muyu-open)
(define-key my/bear-mode-map (kbd "r") #'my/bear-random-game)

(define-derived-mode my/bear-mode special-mode "Bear"
  "带时钟和休息入口的欢迎页。"
  (setq-local cursor-type nil mode-line-format nil header-line-format nil
              show-trailing-whitespace nil truncate-lines t)
  (display-line-numbers-mode -1))

(defun my/bear-snake ()
  "开始贪吃蛇。"
  (interactive)
  (require 'snake)
  (call-interactively #'snake))

(defun my/bear-tetris ()
  "开始俄罗斯方块。"
  (interactive)
  (require 'tetris)
  (call-interactively #'tetris)
  (when (derived-mode-p 'tetris-mode)
    (local-set-key (kbd "x") #'tetris-rotate-prev)
    (setq-local header-line-format
                "  ←/→ 移动   ↑ 或 x 旋转   ↓ 加速   空格 直落   p 暂停   q 结束")))

(defun my/bear-random-game ()
  "随机开始一个小游戏。"
  (interactive)
  (call-interactively (nth (random 2) '(my/bear-snake my/bear-tetris))))

(defun my/bear-date-string ()
  "返回中文日期和星期，不依赖系统语言设置。"
  (concat (format-time-string "%Y年%m月%d日") "  星期"
          (aref ["日" "一" "二" "三" "四" "五" "六"]
                (string-to-number (format-time-string "%w")))))

(defun my/bear-svg (blink width height)
  "生成带时钟与装饰的小熊图像。BLINK 非空时闭眼。"
  (require 'svg)
  (let* ((svg (svg-create 620 330 :viewBox "0 0 620 330"))
         (clock (format-time-string "%H:%M"))
         (date (my/bear-date-string)))
    (svg-text svg clock :x 310 :y 68 :text-anchor "middle"
              :fill "#eee4d9" :font-size 64 :font-family "Iosevka, monospace")
    (svg-text svg date :x 310 :y 99 :text-anchor "middle"
              :fill "#a69cb8" :font-size 18 :font-family "Iosevka, monospace")
    ;; 星星、月亮与植物沿用主题的低饱和配色。
    (svg-circle svg 419 157 15 :fill "#e6b979")
    (svg-circle svg 425 151 14 :fill "#161617")
    (svg-text svg "+" :x 196 :y 158 :fill "#e6b979" :font-size 22 :font-family "monospace")
    (svg-text svg "+" :x 452 :y 204 :fill "#e6b979" :font-size 17 :font-family "monospace")
    (svg-circle svg 170 197 2 :fill "#e6b979")
    (svg-line svg 203 276 203 232 :stroke "#90b99f" :stroke-width 3)
    (svg-ellipse svg 194 245 10 5 :fill "#90b99f" :transform "rotate(35 194 245)")
    (svg-ellipse svg 212 253 10 5 :fill "#90b99f" :transform "rotate(-35 212 253)")
    (svg-line svg 423 276 423 252 :stroke "#90b99f" :stroke-width 3)
    (svg-ellipse svg 416 254 8 4 :fill "#90b99f" :transform "rotate(35 416 254)")
    (svg-ellipse svg 430 254 8 4 :fill "#90b99f" :transform "rotate(-35 430 254)")
    ;; 小熊身体、耳朵和表情。
    (svg-ellipse svg 310 259 49 30 :fill "#80685f")
    (svg-circle svg 274 179 18 :fill "#80685f")
    (svg-circle svg 346 179 18 :fill "#80685f")
    (svg-circle svg 274 179 9 :fill "#b89486")
    (svg-circle svg 346 179 9 :fill "#b89486")
    (svg-ellipse svg 310 208 51 45 :fill "#957b6c")
    (svg-ellipse svg 310 231 23 17 :fill "#d2b9a6")
    (if blink
        (progn (svg-rectangle svg 284 208 10 2 :rx 1 :fill "#302c2e")
               (svg-rectangle svg 326 208 10 2 :rx 1 :fill "#302c2e"))
      (svg-circle svg 289 208 3 :fill "#302c2e")
      (svg-circle svg 331 208 3 :fill "#302c2e"))
    (svg-ellipse svg 310 226 5 3 :fill "#4a3733")
    (svg-rectangle svg 309 229 2 5 :fill "#4a3733")
    (svg-image svg :ascent 'center :width width :height height)))

(defun my/bear--center-line (text width &optional face)
  "按 WIDTH 居中插入 TEXT。"
  (insert (make-string (max 0 (/ (- width (string-width text)) 2)) ?\s))
  (insert (if face (propertize text 'face face) text))
  (insert "\n"))

(defun my/bear--button (label command)
  "插入执行 COMMAND 的 LABEL 按钮。"
  (insert-text-button label 'follow-link t 'help-echo "鼠标点击或按对应字母打开"
                      'action (lambda (_button) (funcall command))))

(defun my/bear-draw ()
  "根据窗口尺寸绘制时钟、小熊和小游戏入口。"
  (when-let* ((buffer (get-buffer my/bear-buffer-name)))
    (let* ((window (get-buffer-window buffer t))
           (frame (if window (window-frame window) (selected-frame)))
           (graphical (and (display-graphic-p frame) (image-type-available-p 'svg)))
           (cols (if window (window-body-width window) 80))
           (rows (if window (window-body-height window) 24))
           (pixel-width (if window (window-body-width window t) 620))
           (pixel-height (if window (window-body-height window t) 480))
           (image-width (max 1 (min 620 (- pixel-width 20) (floor (* pixel-height 1.35)))))
           (image-height (max 1 (floor (* image-width (/ 330.0 620)))))
           (image-cols (ceiling (/ (float image-width) (max 1 (frame-char-width frame)))))
           (image-rows (ceiling (/ (float image-height) (max 1 (frame-char-height frame)))))
           (graphical (and graphical (>= pixel-width 240) (>= pixel-height 180)))
           (content-rows (if graphical (+ image-rows 4) 8))
           (top (max 0 (/ (- rows content-rows) 2)))
           (button-text "[s] 贪吃蛇    [t] 俄罗斯方块    [m] 木鱼    [r] 随机游戏")
           (inhibit-read-only t)
           (old-point (with-current-buffer buffer (point))))
      (with-current-buffer buffer
        (erase-buffer)
        (insert (make-string top ?\n))
        (if graphical
            (progn
              (insert (make-string (max 0 (/ (- cols image-cols) 2)) ?\s))
              (insert-image (my/bear-svg (= (mod my/bear-frame-number 6) 5)
                                         image-width image-height))
              (insert "\n\n"))
          (my/bear--center-line (format-time-string "%H:%M") cols '(:height 1.5 :weight bold))
          (my/bear--center-line (my/bear-date-string) cols 'shadow)
          (insert "\n")
          (my/bear--center-line "  *  ʕ •ᴥ• ʔ  *" cols 'font-lock-comment-face)
          (insert "\n"))
        (let ((compact (< cols (string-width button-text))))
          (insert (make-string (max 0 (/ (- cols (string-width (if compact "[s] 贪吃蛇    [t] 俄罗斯方块" button-text))) 2)) ?\s))
          (my/bear--button "[s] 贪吃蛇" #'my/bear-snake)
          (insert "    ")
          (my/bear--button "[t] 俄罗斯方块" #'my/bear-tetris)
          (if compact
              (progn (insert "\n")
                     (insert (make-string (max 0 (/ (- cols (string-width "[m] 木鱼    [r] 随机游戏")) 2)) ?\s)))
            (insert "    "))
          (my/bear--button "[m] 木鱼" #'my/muyu-open)
          (insert "    ")
          (my/bear--button "[r] 随机游戏" #'my/bear-random-game)
          (insert "\n"))
        (goto-char (min old-point (point-max)))
        (set-buffer-modified-p nil)))))

(defun my/muyu-play-sound ()
  "异步播放木鱼声音；没有音频播放器时保留计数功能。"
  (let* ((file (expand-file-name "wood.wav" my/bear-assets-directory))
         (player (or (executable-find "afplay") (executable-find "paplay")
                     (executable-find "aplay"))))
    (when (and player (file-readable-p file))
      ;; 每次敲击都启动一次短音效，允许相邻声音重叠。
      (setq my/muyu-sound-process
            (make-process :name "bear-wood-sound" :buffer nil :noquery t
                          :command (list player file) :connection-type 'pipe)))))

(defvar my/muyu-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map special-mode-map)
    (define-key map (kbd "SPC") #'my/muyu-knock)
    (define-key map (kbd "RET") #'my/muyu-knock)
    (define-key map (kbd "b") #'my/bear-show)
    (define-key map (kbd "r") #'my/muyu-reset)
    map)
  "木鱼快捷键。")

(define-derived-mode my/muyu-mode special-mode "木鱼"
  "空格或回车敲木鱼，b 返回小熊。"
  (setq-local cursor-type nil mode-line-format nil header-line-format nil)
  (display-line-numbers-mode -1))

(defun my/muyu-draw ()
  "显示木鱼和当前计数。"
  (let* ((width (window-body-width))
         (height (window-body-height))
         (inhibit-read-only t))
    (erase-buffer)
    (insert (make-string (max 0 (/ (- height 9) 2)) ?\n))
    (my/bear--center-line "木  鱼" width '(:height 1.5 :weight bold))
    (insert "\n")
    (my/bear--center-line "  .-~~~~~-." width 'font-lock-comment-face)
    (my/bear--center-line " (  ◡  ◡  )" width 'font-lock-comment-face)
    (my/bear--center-line "  `-.___.-'" width 'font-lock-comment-face)
    (insert "\n")
    (my/bear--center-line (format "敲击次数  %d" my/muyu-count) width 'font-lock-string-face)
    (let ((label "[空格 / 回车] 敲一下    [r] 重置    [b] 返回"))
      (insert (make-string (max 0 (/ (- width (string-width label)) 2)) ?\s))
      (my/bear--button "[空格 / 回车] 敲一下" #'my/muyu-knock)
      (insert "    [r] 重置    [b] 返回\n"))
    (goto-char (point-min))
    (set-buffer-modified-p nil)))

(defun my/muyu-knock ()
  "敲一下木鱼并增加计数。"
  (interactive)
  (cl-incf my/muyu-count)
  (my/muyu-play-sound)
  (my/muyu-draw))

(defun my/muyu-reset ()
  "重置本次会话的敲击次数。"
  (interactive)
  (setq my/muyu-count 0)
  (my/muyu-draw))

(defun my/muyu-open ()
  "打开木鱼。"
  (interactive)
  (let ((buffer (get-buffer-create my/muyu-buffer-name)))
    (switch-to-buffer buffer)
    (unless (derived-mode-p 'my/muyu-mode) (my/muyu-mode))
    (my/muyu-draw)))

(defun my/bear-tick ()
  "小熊可见时更新时钟和动画，不可见时停止计时。"
  (if (get-buffer-window my/bear-buffer-name t)
      (progn (cl-incf my/bear-frame-number) (my/bear-draw))
    (when (timerp my/bear-timer) (cancel-timer my/bear-timer))
    (setq my/bear-timer nil)))

(defun my/bear-update-visibility (&optional _frame)
  "只在欢迎页可见时运行刷新计时器。"
  (if (get-buffer-window my/bear-buffer-name t)
      (unless (timerp my/bear-timer)
        (setq my/bear-timer (run-with-timer 2 2 #'my/bear-tick)))
    (when (timerp my/bear-timer) (cancel-timer my/bear-timer))
    (setq my/bear-timer nil)))

(defun my/bear-window-size-changed (&optional _frame)
  "窗口尺寸变化时重新居中。"
  (when (get-buffer-window my/bear-buffer-name t) (my/bear-draw)))

(defun my/bear-buffer ()
  "返回小熊欢迎页缓冲区。"
  (let ((buffer (get-buffer-create my/bear-buffer-name)))
    (with-current-buffer buffer
      (unless (derived-mode-p 'my/bear-mode) (my/bear-mode)))
    (my/bear-draw)
    buffer))

(defun my/bear-show ()
  "在当前窗口显示小熊欢迎页。"
  (interactive)
  (switch-to-buffer (my/bear-buffer))
  (my/bear-draw)
  (my/bear-update-visibility))

(defun my/bear-initial-buffer ()
  "启动时若已有文件或目录则显示它，否则显示小熊。"
  (or (seq-find (lambda (buffer)
                  (with-current-buffer buffer
                    (or buffer-file-name (derived-mode-p 'dired-mode))))
                (buffer-list))
      (my/bear-buffer)))

(defun my/bear-after-file-close (window)
  "关闭最后一个文件后，在空闲的 WINDOW 显示小熊。"
  (when (and (window-live-p window) (one-window-p t)
             (not (seq-some #'buffer-file-name (buffer-list)))
             (memq (window-buffer window)
                   (delq nil (list (get-buffer "*scratch*") (get-buffer my/bear-buffer-name)))))
    (set-window-buffer window (my/bear-buffer))))

(add-hook 'window-buffer-change-functions #'my/bear-update-visibility)
(add-hook 'window-size-change-functions #'my/bear-window-size-changed)
(setq initial-buffer-choice #'my/bear-initial-buffer)
(provide 'init-bear)
;;; init-bear.el ends here
