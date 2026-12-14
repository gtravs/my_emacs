;;; init-bear.el --- 小熊时钟与休息角落 -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'seq)
(require 'button)
(require 'json)
(require 'subr-x)

(defvar my/bear-buffer-name "*bear*" "小熊欢迎页缓冲区名。")
(defvar my/bear-timer nil "欢迎页可见时的刷新计时器。")
(defvar my/bear-frame-number 0 "小熊动画帧。")
(defvar my/bear-music-timer nil "音乐动画计时器。")
(defvar my/bear-hero-cache (make-hash-table :test #'equal) "缓存小熊动画帧。")
(defvar-local my/bear-hero-marker nil "小熊图像在缓冲区中的位置。")
(defvar-local my/bear-hero-size nil "小熊图像尺寸。")

(defvar my/muyu-count 0 "本次 Emacs 会话中敲木鱼的次数。")
(defvar my/muyu-last-knock 0 "最近一次敲击的时间。")
(defvar my/muyu-animation-timer nil "木棒回弹计时器。")
(defvar my/muyu-image-cache nil "按尺寸缓存木鱼动画帧。")
(defvar my/muyu-sound-process nil "正在播放的木鱼声音进程。")
(defvar my/bear-system-data nil "最近一次读取的本机系统信息。")
(defvar my/bear-system-updated 0 "最近一次发起系统信息读取的时间。")
(defvar my/bear-system-process nil "异步读取本机系统信息的进程。")
(defvar my/bear-live-data nil "最近一次 CPU、网络和音乐状态采样。")
(defvar my/bear-live-process nil "实时状态采样进程。")
(defvar my/bear-live-last-start 0 "采样进程最近启动时间。")


(defvar my/bear-assets-directory
  (expand-file-name "assets/" (file-name-directory (or load-file-name buffer-file-name)))
  "欢迎页资源目录。")

(defvar my/bear-mode-map (make-sparse-keymap) "小熊欢迎页快捷键。")
(set-keymap-parent my/bear-mode-map special-mode-map)
(dolist (key '("s" "t" "r" "m" "SPC" "RET"))
  (define-key my/bear-mode-map (kbd key) nil))
(define-key my/bear-mode-map (kbd "SPC") #'my/muyu-knock)
(define-key my/bear-mode-map (kbd "RET") #'my/muyu-knock)
(define-key my/bear-mode-map (kbd "m") #'my/muyu-knock)
(define-key my/bear-mode-map (kbd "r") #'my/muyu-reset)

(define-derived-mode my/bear-mode special-mode "Bear"
  "小熊时钟；空格、回车或点击木鱼敲击，r 重置计数。"
  (setq-local cursor-type nil mode-line-format nil header-line-format nil
              show-trailing-whitespace nil truncate-lines t)
  (display-line-numbers-mode -1))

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
    ;; 呼吸星光：随小熊动画缓慢变化，不影响输入。
    (let* ((phase (mod my/bear-frame-number 24))
           (bright (if (< phase 12) "#d3a6fa" "#7fc4c2")))
      (dolist (star '((100 75 2) (130 130 1) (485 85 2) (520 150 1)
                      (92 235 1) (520 250 2) (245 125 1) (389 119 1)))
        (svg-circle svg (nth 0 star) (nth 1 star) (nth 2 star)
                    :fill bright :opacity 0.75))
      (svg-circle svg 310 209 78 :fill "none" :stroke bright :stroke-width 1 :opacity 0.16)
      (svg-circle svg 310 209 91 :fill "none" :stroke "#e6b979" :stroke-width 1 :opacity 0.08))
    ;; 音乐应用正在输出时，显示轻柔变化的音符和均衡器装饰。
    ;; 这是播放状态驱动的装饰动画，不读取或分析声音内容。
    (when (eq (alist-get 'music my/bear-live-data) t)
      (let ((colors ["#c4a6ee" "#83c8bb" "#e6bd86" "#8fbbe9"]))
        (dotimes (i 7)
          (let* ((height (+ 7 (round (* 8 (+ 1 (sin (+ (* (/ float-pi 12) (mod my/bear-frame-number 24)) (* i 0.8))))))))
                 (color (aref colors (mod i 4))))
            (svg-rectangle svg (+ 62 (* i 9)) (- 263 height) 5 height
                           :rx 2 :fill color :opacity 0.8)
            (svg-rectangle svg (+ 500 (* i 9)) (- 263 height) 5 height
                           :rx 2 :fill color :opacity 0.8)))
        (svg-text svg "♪" :x 128 :y (+ 180 (round (* 3 (sin (* (/ float-pi 12) (mod my/bear-frame-number 24))))))
                  :fill "#c4a6ee" :font-size 22 :font-family "sans-serif")
        (svg-text svg "♫" :x 476 :y (- 180 (round (* 3 (sin (* (/ float-pi 12) (mod my/bear-frame-number 24))))))
                  :fill "#83c8bb" :font-size 19 :font-family "sans-serif")))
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

(defun my/bear-hero-image (width height)
  "返回按尺寸和音乐动画状态缓存的小熊图片。"
  (let* ((music (eq (alist-get 'music my/bear-live-data) t))
         (blink (= (mod my/bear-frame-number 120) 115))
         (key (list (format-time-string "%Y%m%d%H%M") width height music blink
                    (mod my/bear-frame-number 24)))
         (cached (gethash key my/bear-hero-cache)))
    (or cached
        (progn
          (when (> (hash-table-count my/bear-hero-cache) 64)
            (clrhash my/bear-hero-cache))
          (let ((image (my/bear-svg blink width height)))
            (puthash key image my/bear-hero-cache)
            image)))))

(defun my/bear-animate ()
  "只刷新小熊图像，不重绘木鱼和系统信息。"
  (let* ((buffer (get-buffer my/bear-buffer-name))
         (window (and buffer (get-buffer-window buffer t))))
    (if (and window (eq (alist-get 'music my/bear-live-data) t))
        (with-current-buffer buffer
          (when (and (markerp my/bear-hero-marker)
                     (marker-position my/bear-hero-marker) my/bear-hero-size)
            (cl-incf my/bear-frame-number)
            (let ((inhibit-read-only t)
                  (pos (marker-position my/bear-hero-marker)))
              (when (< pos (point-max))
                (with-silent-modifications
                  (put-text-property pos (1+ pos) 'display
                                     (my/bear-hero-image (car my/bear-hero-size)
                                                         (cdr my/bear-hero-size))))
                (force-window-update buffer)))))
      (my/bear-stop-animation))))

(defun my/bear-stop-animation ()
  "停止音乐动画计时器。"
  (when (timerp my/bear-music-timer) (cancel-timer my/bear-music-timer))
  (setq my/bear-music-timer nil))

(defun my/bear-sync-animation ()
  "根据播放状态启动或停止局部动画。"
  (if (and (eq (alist-get 'music my/bear-live-data) t)
           (get-buffer-window my/bear-buffer-name t)
           (display-graphic-p (window-frame (get-buffer-window my/bear-buffer-name t))))
      (unless (timerp my/bear-music-timer)
        (setq my/bear-music-timer (run-with-timer 0 0.067 #'my/bear-animate)))
    (my/bear-stop-animation)))

(defun my/bear--center-line (text width &optional face)
  "按 WIDTH 居中插入 TEXT。"
  (insert (make-string (max 0 (/ (- width (string-width text)) 2)) ?\s))
  (insert (if face (propertize text 'face face) text))
  (insert "\n"))

(defun my/bear--button (label command)
  "插入执行 COMMAND 的 LABEL 按钮。"
  (insert-text-button label 'follow-link t 'help-echo "鼠标点击或按对应字母打开"
                      'action (lambda (_button) (funcall command))))

(defun my/bear-refresh-system ()
  "每 20 秒异步更新一次本机状态，不阻塞欢迎页。"
  (let ((helper (expand-file-name "scripts/bear-system.py" user-emacs-directory)))
    (when (and (eq system-type 'darwin) (file-readable-p helper)
               (file-executable-p "/usr/bin/python3")
               (> (- (float-time) my/bear-system-updated) 20)
               (not (and my/bear-system-process (process-live-p my/bear-system-process))))
      (setq my/bear-system-updated (float-time))
      ;; 直接收集进程输出，避免异步销毁缓冲区干扰全局模式初始化。
      (let ((output ""))
        (setq my/bear-system-process
              (make-process :name "bear-system" :buffer nil :noquery t
                            :command (list "/usr/bin/python3" helper)
                            :filter (lambda (_process chunk) (setq output (concat output chunk)))
                            :sentinel
                            (lambda (process _event)
                              (when (and (eq (process-status process) 'exit)
                                         (= (process-exit-status process) 0))
                                (condition-case nil
                                    (setq my/bear-system-data
                                          (json-parse-string output :object-type 'alist))
                                  (error nil))))))))))

(defun my/bear-live-start ()
  "仅在欢迎页可见时启动实时采样；失败时限制重试频率。"
  (let ((helper (expand-file-name "scripts/bear-live.py" user-emacs-directory)))
    (when (and (get-buffer-window my/bear-buffer-name t)
               (eq system-type 'darwin) (file-readable-p helper)
               (not (and my/bear-live-process (process-live-p my/bear-live-process)))
               (> (- (float-time) my/bear-live-last-start) 10))
      (setq my/bear-live-last-start (float-time))
      (let ((pending ""))
        (setq my/bear-live-process
              (make-process :name "bear-live" :buffer nil :noquery t
                            :command (list "/usr/bin/python3" helper)
                            :filter
                            (lambda (_process chunk)
                              (setq pending (concat pending chunk))
                              (let ((parts (split-string pending "\n")))
                                (setq pending (car (last parts)))
                                (dolist (line (butlast parts))
                                  (condition-case nil
                                      (progn
                                        (setq my/bear-live-data
                                              (json-parse-string line :object-type 'alist
                                                                 :false-object nil :null-object nil))
                                        (my/bear-sync-animation))
                                    (error nil)))))))))))

(defun my/bear-live-stop ()
  "欢迎页不可见时停止实时采样。"
  (my/bear-stop-animation)
  (when (and my/bear-live-process (process-live-p my/bear-live-process))
    (delete-process my/bear-live-process))
  (setq my/bear-live-process nil my/bear-live-data nil my/bear-live-last-start 0))

(defun my/bear-live-value (key)
  "返回缓存的实时状态 KEY。"
  (let ((value (alist-get key my/bear-live-data)))
    (if (and (stringp value) (not (string-empty-p value))) value "--")))

(defun my/bear-system-value (key)
  "从缓存获取 KEY 对应的系统信息，缺失时显示占位。"
  (let ((value (alist-get key my/bear-system-data)))
    (if (and (stringp value) (not (string-empty-p value))) value "--")))

(defun my/bear-system-svg (width)
  "绘制 CPU、网络、内存、磁盘及其他系统状态。"
  (require 'svg)
  (let* ((svg (svg-create 620 235 :viewBox "0 0 620 235"))
         (load (condition-case nil (format "%.2f" (/ (float (car (load-average))) 100.0)) (error "--")))
         (iface (my/bear-system-value 'interface))
         (ip-label (if (equal iface "--") "本机 IPv4" (concat "本机 IPv4 · " iface)))
         (items `((10 8 "CPU 使用率" ,(my/bear-live-value 'cpu) "#c4a6ee")
                  (216 8 "内存可用 · 估算" ,(my/bear-system-value 'memory) "#83c8bb")
                  (422 8 "磁盘可用" ,(my/bear-system-value 'disk) "#e6bd86")
                  (10 83 ,ip-label ,(my/bear-system-value 'ip) "#8fbbe9")
                  (216 83 "电池电量" ,(my/bear-system-value 'battery) "#e6bd86")
                  (422 83 "系统运行" ,(my/bear-system-value 'uptime) "#d2a8dc")
                  (10 158 "系统负载 · 1分钟" ,load "#b7a9e5")
                  (216 158 "网络下载 ↓" ,(my/bear-live-value 'download) "#83c8bb")
                  (422 158 "网络上传 ↑" ,(my/bear-live-value 'upload) "#8fbbe9"))))
    (dolist (item items)
      (let ((x (nth 0 item)) (y (nth 1 item)) (color (nth 4 item)))
        (svg-rectangle svg x y 188 68 :rx 15 :fill "#20212b" :stroke "#343345" :stroke-width 1)
        (svg-circle svg (+ x 19) (+ y 19) 4 :fill color)
        (svg-text svg (nth 2 item) :x (+ x 30) :y (+ y 23) :fill "#aaa3b7"
                  :font-size 12 :font-family "PingFang SC, sans-serif")
        (svg-text svg (nth 3 item) :x (+ x 18) :y (+ y 50) :fill color
                  :font-size 18 :font-family "PingFang SC, sans-serif")))
    (svg-image svg :ascent 'center :width width :height (round (* width (/ 235.0 620))))))

(defun my/bear--draw-system (cols frame pixel-width pixel-height graphical)
  "在欢迎页底部显示系统状态。"
  (my/bear-refresh-system)
  (my/bear-live-start)
  (if (and graphical (> pixel-width 430))
      (let* ((width (min 620 (- pixel-width 30) (floor (* pixel-height 0.95))))
             (columns (ceiling (/ (float width) (max 1 (frame-char-width frame))))))
        (insert "\n")
        (insert (make-string (max 0 (/ (- cols columns) 2)) ?\s))
        (insert-image (my/bear-system-svg width))
        (insert "\n"))
    (my/bear--center-line
     (format "CPU %s  下行 %s  上行 %s  IP %s"
             (my/bear-live-value 'cpu) (my/bear-live-value 'download)
             (my/bear-live-value 'upload) (my/bear-system-value 'ip))
     cols 'shadow)))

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
           (image-width (max 1 (min 620 (- pixel-width 20) (floor (* pixel-height 0.95)))))
           (image-height (max 1 (floor (* image-width (/ 330.0 620)))))
           (image-cols (ceiling (/ (float image-width) (max 1 (frame-char-width frame)))))
           (image-rows (ceiling (/ (float image-height) (max 1 (frame-char-height frame)))))
           (graphical (and graphical (>= pixel-width 240) (>= pixel-height 180)))
           (content-rows (if graphical
                             (+ image-rows 5
                                (ceiling (/ (* (min 205 (floor (* pixel-height 0.30))) (/ 240.0 360))
                                            (max 1 (frame-char-height frame))))
                                (ceiling (/ (* (min 620 (- pixel-width 30) (floor (* pixel-height 0.95))) (/ 235.0 620))
                                            (max 1 (frame-char-height frame)))))
                           13))
           (top (max 0 (/ (- rows content-rows) 2)))
           (inhibit-read-only t)
           (old-point (with-current-buffer buffer (point))))
      (with-current-buffer buffer
        (erase-buffer)
        (insert (make-string top ?\n))
        (if graphical
            (progn
              (insert (make-string (max 0 (/ (- cols image-cols) 2)) ?\s))
              (setq-local my/bear-hero-marker (copy-marker (point))
                          my/bear-hero-size (cons image-width image-height))
              (insert-image (my/bear-hero-image image-width image-height))
              (insert "\n\n"))
          (my/bear--center-line (format-time-string "%H:%M") cols '(:height 1.5 :weight bold))
          (my/bear--center-line (my/bear-date-string) cols 'shadow)
          (insert "\n")
          (my/bear--center-line "  *  ʕ •ᴥ• ʔ  *" cols 'font-lock-comment-face)
          (insert "\n"))
        (my/bear--draw-muyu cols frame pixel-width pixel-height graphical)
        (when (>= rows 20)
          (my/bear--draw-system cols frame pixel-width pixel-height graphical))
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

(defun my/muyu-image (file width struck)
  "生成带木棒的立体木鱼图像；STRUCK 控制敲击姿势。"
  (require 'svg)
  (let* ((key (list file width struck))
         (cached (assoc key my/muyu-image-cache)))
    (or (cdr cached)
        (let* ((svg (svg-create 360 240 :viewBox "0 0 360 240"))
               (transform (if struck "rotate(-28 326 190)" "rotate(0 326 190)")))
          (svg-embed svg file "image/png" nil :x 0 :y 0 :width 360 :height 240)
          ;; 独立的立体木棒素材，以右下方为支点摆动。
          (let ((mallet (expand-file-name "muyu-mallet.png" my/bear-assets-directory)))
            (when (file-readable-p mallet)
              (svg-embed svg mallet "image/png" nil :x 195 :y 20 :width 160 :height 180
                         :transform transform)))
          (let ((image (svg-image svg :ascent 'center :width width
                                  :height (round (* width (/ 240.0 360))))))
            (push (cons key image) my/muyu-image-cache)
            image)))))

(defun my/bear--draw-muyu (cols frame pixel-width pixel-height graphical)
  "在小熊下方绘制可点击的木鱼。"
  (let* ((file (expand-file-name "muyu-3d.png" my/bear-assets-directory))
         (width (max 50 (min 205 (- pixel-width 30) (floor (* pixel-height 0.30)))))
         (image (when (and graphical (file-readable-p file) (image-type-available-p 'png))
                  (my/muyu-image file width (< (- (float-time) my/muyu-last-knock) 0.16))))
         (label (if (< (- (float-time) my/muyu-last-knock) 0.6)
                    "✦  心安 +1  ✦" "轻敲木鱼  ·  静心片刻"))
         (hint (format "空格 / 回车 / 点击敲击     已敲 %d 次     r 重置" my/muyu-count)))
    (if image
        (progn
          (insert (make-string (max 0 (/ (- cols (ceiling (/ (float width) (max 1 (frame-char-width frame))))) 2)) ?\s))
          (insert-text-button "木鱼" 'display image 'follow-link t
                              'face '(:underline nil :box nil) 'mouse-face '(:underline nil :box nil)
                              'help-echo "点击敲木鱼"
                              'action (lambda (_) (my/muyu-knock)))
          (insert "\n"))
      (let ((art '("     ╭───────╮" "   ╭─╯  ◡  ◡  ╰─╮" "   ╰───╮  ╭───╯" "       ╰──╯")))
        (dolist (line art) (my/bear--center-line line cols '(:foreground "#c49a7d")))))
    (my/bear--center-line label cols '(:foreground "#e8c8a9" :weight bold))
    (my/bear--center-line hint cols '(:foreground "#aaa0b8"))))

(defun my/muyu-knock ()
  "敲一下木鱼，并立即播放音效。"
  (interactive)
  (cl-incf my/muyu-count)
  (setq my/muyu-last-knock (float-time))
  (my/muyu-play-sound)
  (my/bear-draw)
  (when (timerp my/muyu-animation-timer) (cancel-timer my/muyu-animation-timer))
  (setq my/muyu-animation-timer (run-at-time 0.17 nil #'my/bear-draw)))

(defun my/muyu-reset ()
  "重置本次会话的敲击次数。"
  (interactive)
  (setq my/muyu-count 0 my/muyu-last-knock 0)
  (my/bear-draw))

(defun my/bear-tick ()
  "小熊可见时更新时钟和动画，不可见时停止计时。"
  (if (get-buffer-window my/bear-buffer-name t)
      (progn (my/bear-live-start) (cl-incf my/bear-frame-number) (my/bear-draw))
    (when (timerp my/bear-timer) (cancel-timer my/bear-timer))
    (setq my/bear-timer nil)
    (my/bear-live-stop)))

(defun my/bear-update-visibility (&optional _frame)
  "只在欢迎页可见时运行刷新计时器。"
  (if (get-buffer-window my/bear-buffer-name t)
      (unless (timerp my/bear-timer)
        (setq my/bear-timer (run-with-timer 2 2 #'my/bear-tick)))
    (when (timerp my/bear-timer) (cancel-timer my/bear-timer))
    (setq my/bear-timer nil)
    (my/bear-live-stop)))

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
;; EGAF 图形版主页与主页内嵌搜索（此前忘记同步的模块）。
(require 'init-bear-egaf nil t)

(provide 'init-bear)
;;; init-bear.el ends here
