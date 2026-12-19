;;; init-bear-egaf.el --- EGAF 小熊主页 -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'init-bear-search)
(use-package egaf :ensure t :defer t)
(defvar my/bear-egaf-app nil "小熊主页的 EGAF 应用。")
(defvar my/bear-egaf-mount-timer nil "延迟挂载计时器。")
(defvar my/bear-egaf-mounting nil "防止重复挂载。")
(defvar my/bear-egaf-failed nil "本次会话中图形挂载失败时使用原主页。")

(defun my/bear-egaf-live-p ()
  "小熊 EGAF 界面是否已挂载。"
  (and (fboundp 'egaf-live-p) (egaf-live-p my/bear-egaf-app)))

(defun my/bear-egaf-card (label value color)
  "绘制 LABEL、VALUE 和强调色 COLOR 对应的状态卡片。"
  (egaf-vstack :height 70.0 :padding '(11 14) :gap 6.0
               :bg "#1b1e29" :border "#303747" :border-width 1.0 :radius 12.0
    (egaf-hstack :gap 7.0 :align 'center
      (egaf-shape 'circle :width 7.0 :height 7.0 :r 3.5 :fill color)
      (egaf-text label :size 11.0 :color "#a8a6b8" :ellipsis t))
    (egaf-text value :size 19.0 :weight 'bold :color color :ellipsis t)))

(defun my/bear-egaf-bear (size)
  "生成 SIZE 大小的小熊与星光矢量画。"
  (let* ((blink (= (mod my/bear-frame-number 120) 115))
         (dancing (my/bear-rhythm-playing-p))
         (phase my/bear-rhythm-phase)
         (walk-phase (* (float-time) 7.0))
         (sway (if dancing (* 8.0 (sin phase)) (* 2.0 (sin walk-phase))))
         (bounce (if dancing (* 3.0 (- 1.0 (cos (* 2 phase)))) (* 2.0 (abs (sin walk-phase))))))
    (egaf-vector :width size :height size :view-box '(240 240)
      (when dancing
        (list :circle :cx (+ 75 sway) :cy (- 151 bounce (* 8 (sin phase))) :r 17 :fill "#806a62"))
      (when dancing
        (list :circle :cx (+ 165 sway) :cy (- 151 bounce (* -8 (sin phase))) :r 17 :fill "#806a62"))
      (list :circle :cx (+ 78 sway) :cy (- 88 bounce) :r 21 :fill "#806c64")
      (list :circle :cx (+ 162 sway) :cy (- 88 bounce) :r 21 :fill "#806c64")
      (list :circle :cx (+ 78 sway) :cy (- 88 bounce) :r 12 :fill "#b59688")
      (list :circle :cx (+ 162 sway) :cy (- 88 bounce) :r 12 :fill "#b59688")
      ;; 小脚交替抬起；双手画在身体后方。
      (list :circle :cx (+ 88 sway) :cy (- 168 bounce) :r 12 :fill "#705d57")
      (list :circle :cx (+ 152 sway) :cy (- 168 bounce) :r 12 :fill "#705d57")
      (list :circle :cx (+ 102 sway) :cy (- 205 bounce (* 4 (max 0 (sin walk-phase)))) :r 9 :fill "#705d57")
      (list :circle :cx (+ 138 sway) :cy (- 205 bounce (* 4 (max 0 (- (sin walk-phase))))) :r 9 :fill "#705d57")
      (list :circle :cx (+ 120 (* 0.5 sway)) :cy (- 164 bounce) :r 50 :fill "#806a62")
      (list :circle :cx (+ 120 sway) :cy (- 116 bounce) :r 56 :fill "#997f70")
      (list :circle :cx (+ 120 sway) :cy (- 139 bounce) :r 23 :fill "#d7bca8")
      (if blink (list :line :x1 (+ 94 sway) :y1 (- 117 bounce) :x2 (+ 103 sway) :y2 (- 117 bounce) :stroke "#392d2e" :line-width 3.0)
        (list :circle :cx (+ 99 sway) :cy (- 117 bounce) :r 3.5 :fill "#392d2e"))
      (if blink (list :line :x1 (+ 137 sway) :y1 (- 117 bounce) :x2 (+ 146 sway) :y2 (- 117 bounce) :stroke "#392d2e" :line-width 3.0)
        (list :circle :cx (+ 142 sway) :cy (- 117 bounce) :r 3.5 :fill "#392d2e"))
      (list :circle :cx (+ 120 sway) :cy (- 135 bounce) :r 4 :fill "#4a3733")
      (list :line :x1 (+ 120 sway) :y1 (- 138 bounce) :x2 (+ 120 sway) :y2 (- 144 bounce) :stroke "#4a3733" :line-width 2.0))))

(defvar my/bear-egaf-motion-timer nil "主页可见时的散步计时器。")
(defun my/bear-egaf-motion-tick ()
  (if (and (my/bear-egaf-live-p) (get-buffer-window my/bear-buffer-name t))
      (unless (my/bear-rhythm-playing-p) (ignore-errors (egaf-refresh my/bear-egaf-app)))
    (when (timerp my/bear-egaf-motion-timer) (cancel-timer my/bear-egaf-motion-timer))
    (setq my/bear-egaf-motion-timer nil)))
(defun my/bear-egaf-walkway (width)
  "在主页保留的活动区域中让小熊往返。"
  (let* ((size 58.0) (available (max 0.0 (- width size 30.0)))
         (x (if (my/bear-rhythm-playing-p) (/ available 2.0)
              (* available (/ (+ 1.0 (sin (* 0.36 (float-time)))) 2.0)))))
    (egaf-zstack :width 'fill :height 58.0 :align 'start :justify 'start
      (egaf-box :width size :height size :position 'absolute :left x :top 0.0
        (my/bear-egaf-bear size)))))
(defun my/bear-egaf-music ()
  "播放音乐时显示柔和的动态均衡器。"
  (when (my/bear-rhythm-playing-p)
    (apply #'egaf-hstack :height 22.0 :gap 4.0 :align 'end
           (cl-loop for i from 0 below 9
                    for h = (+ 5.0 (* 12.0 (abs (sin (+ (* my/bear-frame-number 0.25) (* i 0.8))))))
                    collect (egaf-box :width 5.0 :height h :radius 2.5
                                      :bg (aref ["#c4a6ee" "#83c8bb" "#e6bd86" "#8fbbe9"] (mod i 4)))))))

(defun my/bear-egaf-muyu (size)
  "显示尺寸为 SIZE 的木鱼和可动木棒。"
  (let* ((hit (< (- (float-time) my/muyu-last-knock) 0.17))
         (fish (expand-file-name "muyu-3d.png" my/bear-assets-directory))
         (mallet (expand-file-name "muyu-mallet.png" my/bear-assets-directory)))
    (egaf-vstack :align 'center :gap 5.0
      (egaf-zstack :width size :height (* size 0.69) :align 'center :justify 'center
                   :on-click (lambda (_event) (my/muyu-knock))
        (egaf-image fish :width size :height (* size 0.69) :fit 'contain)
        (egaf-image mallet :width (* size 0.44) :height (* size 0.5)
                    :position 'absolute :right (* size 0.03) :top (* size 0.07)
                    :rotation (if hit -0.48 0.0) :fit 'contain))
      (egaf-text (if hit "✦  心安 +1" "轻敲木鱼 · 静心片刻")
                 :size 13.0 :weight 'bold :color "#e8c8a9")
      (egaf-text (format "空格 / 回车 / 点击  ·  已敲 %d 次  ·  r 重置" my/muyu-count)
                 :size 11.0 :color "#a8a6b8"))))

;; 工作台只存在于小熊主页；四个入口共享一个内容区域。
(defvar my/bear-workbench-tab 'search "小熊工作台当前选中的功能。")
(defvar my/bear-egaf-samples nil "本次可见期间的系统状态采样。")
(defvar my/bear-egaf-sample-time 0 "上一次状态采样时间。")

(defun my/bear-egaf-select-tab (tab)
  "选择小熊工作台 TAB。"
  (when (memq tab '(search recent monitor help))
    (setq my/bear-workbench-tab tab)
    (when (my/bear-egaf-live-p) (egaf-refresh my/bear-egaf-app))))

(defun my/bear-egaf-number (value)
  "将 CPU 百分比或网络速度 VALUE 转为数值。"
  (when (and (stringp value)
             (string-match "\\`[[:space:]]*\\([0-9]+\\(?:\\.[0-9]+\\)?\\)" value))
    (let ((number (string-to-number (match-string 1 value))))
      (cond ((string-match-p "GB/s" value) (* number 1000000000.0))
            ((string-match-p "MB/s" value) (* number 1000000.0))
            ((string-match-p "KB/s" value) (* number 1000.0))
            (t (float number))))))

(defun my/bear-egaf-record-sample ()
  "限频记录真实采样值，供迷你趋势图使用。"
  (when (and my/bear-live-data (> (- (float-time) my/bear-egaf-sample-time) 1.8))
    (let ((cpu (my/bear-egaf-number (my/bear-live-value 'cpu)))
          (down (my/bear-egaf-number (my/bear-live-value 'download)))
          (up (my/bear-egaf-number (my/bear-live-value 'upload))))
      (when (or cpu down up)
        (setq my/bear-egaf-sample-time (float-time))
        (push (list cpu down up) my/bear-egaf-samples)
        (when (> (length my/bear-egaf-samples) 24)
          (setcdr (nthcdr 23 my/bear-egaf-samples) nil))))))

(defun my/bear-egaf-sparkline (values color)
  "根据 VALUES 生成 COLOR 的小型趋势图。"
  (let* ((valid (cl-remove-if-not #'numberp values))
         (maximum (if valid (max 1.0 (apply #'max valid)) 1.0))
         (n (length valid))
         (points (cl-loop for value in valid for i from 0
                          collect (list (if (> n 1) (* 240.0 (/ (float i) (1- n))) 0.0)
                                        (- 36.0 (* 30.0 (/ (float (or value 0)) maximum)))))))
    (if (< (length valid) 2)
        (egaf-text "正在收集数据…" :size 11.0 :color "#777c8e")
      (egaf-vector :width 'fill :height 34.0 :view-box '(240 44)
        '(:line :x1 0 :y1 39 :x2 240 :y2 39 :stroke "#343847" :line-width 1.0)
        (list :polyline :points points :stroke color :line-width 2.0)))))

(defun my/bear-egaf-section-tab (tab label caption color)
  "构造工作台 TAB、LABEL、CAPTION 和强调色 COLOR。"
  (let ((active (eq my/bear-workbench-tab tab)))
    (egaf-vstack :height 58.0 :padding '(9 13) :gap 4.0
                 :bg (if active "#302d47" "#1b1e29")
                 :border (if active color "#343847") :border-width 1.0 :radius 12.0
                 :hover (list :bg "#2a2d3b")
                 :on-click (lambda (_event) (my/bear-egaf-select-tab tab))
      (egaf-hstack :gap 7.0 :align 'center
        (egaf-shape 'circle :width 7.0 :height 7.0 :r 3.5 :fill color)
        (egaf-text label :size 13.0 :weight 'bold :color "#eeebf4" :ellipsis t))
      (egaf-text caption :size 10.0 :color "#aaa8b8" :ellipsis t))))

(defvar my/bear-egaf-recent-cache nil "最近文件面板的短期缓存。")
(defvar my/bear-egaf-recent-cache-time 0 "最近文件缓存更新时间。")
(defvar my/bear-egaf-recent-cache-list nil "缓存对应的 recentf 列表。")

(defun my/bear-egaf-recent-files ()
  "返回最近使用的本地普通文件，最多四项。"
  (when (require 'recentf nil t)
    (when (or (> (- (float-time) my/bear-egaf-recent-cache-time) 10)
              (not (equal recentf-list my/bear-egaf-recent-cache-list)))
      (setq my/bear-egaf-recent-cache-time (float-time)
            my/bear-egaf-recent-cache-list (copy-sequence recentf-list)
            my/bear-egaf-recent-cache
            (seq-take (seq-filter (lambda (f)
                                    (and (stringp f) (not (file-remote-p f))
                                         (file-regular-p f)))
                                  (seq-take recentf-list 100))
                      4)))
    my/bear-egaf-recent-cache))

(defun my/bear-egaf-recent-row (file)
  "为最近的 FILE 创建可点击的一行。"
  (let ((path file))
    (egaf-hstack :width 'fill :height 34.0 :padding '(6 9) :gap 8.0 :align 'center
                 :radius 8.0 :hover (list :bg "#303342")
                 :on-click (lambda (_event) (find-file path))
      (egaf-text "›" :size 16.0 :color "#c4a6ee")
      (egaf-text (file-name-nondirectory path) :size 12.0 :color "#e6e4ed" :flex 1.0 :ellipsis t)
      (egaf-text (abbreviate-file-name (file-name-directory path))
                 :size 10.0 :color "#9693a7" :width 170.0 :ellipsis t))))

(defun my/bear-egaf-monitor-item (label value values color)
  "绘制带 LABEL、VALUE、VALUES 和 COLOR 的监控趋势。"
  (egaf-vstack :height 82.0 :padding '(10 12) :gap 4.0
               :bg "#20232e" :border "#303747" :border-width 1.0 :radius 10.0
    (egaf-hstack :width 'fill :justify 'between
      (egaf-text label :size 11.0 :color "#aaa8b8")
      (egaf-text value :size 13.0 :weight 'bold :color color :ellipsis t))
    (my/bear-egaf-sparkline values color)))

(defun my/bear-egaf-workbench-body (width)
  "按照当前选择生成适合 WIDTH 的工作台内容。"
  (pcase my/bear-workbench-tab
    ('recent
     (let ((files (my/bear-egaf-recent-files)))
       (egaf-vstack :width 'fill :gap 4.0
         (egaf-hstack :width 'fill :justify 'between :align 'center
           (egaf-text "最近打开" :size 15.0 :weight 'bold :color "#eeeaf2")
           (egaf-button "查看全部" :variant 'ghost :size 'xs
                        :on-click (lambda (_event) (call-interactively #'my/recent-files))))
         (if files
             (mapcar #'my/bear-egaf-recent-row files)
           (egaf-text "暂无最近文件，打开文件后会显示在这里。" :size 12.0 :color "#aaa8b8")))))
    ('monitor
     (let* ((data (and (boundp 'my/mo-status-data) my/mo-status-data))
            (samples (and (boundp 'my/mo-status-samples) (reverse my/mo-status-samples)))
            (values (lambda (key) (mapcar (lambda (sample) (alist-get key sample)) samples)))
            (fmt (lambda (key suffix) (let ((v (and data (my/mo--metric data key))))
                                        (if (numberp v) (format "%.1f%s" v suffix) "--"))))
            (proc (and data (car (alist-get 'top_processes data))))
            (read-rate (and data (my/mo--metric data 'disk-read)))
            (write-rate (and data (my/mo--metric data 'disk-write))))
       (egaf-vstack :width 'fill :gap 10.0
         (egaf-hstack :width 'fill :justify 'between :align 'center
           (egaf-vstack :gap 3.0
             (egaf-text "系统趋势" :size 16.0 :weight 'bold :color "#eeeaf2")
             (egaf-text "CPU、内存、磁盘与网络 · 最近采样" :size 10.0 :color "#9595a8"))
           (egaf-button "详细监控" :variant 'ghost :size 'xs
                        :on-click (lambda (_event) (call-interactively #'egaf-monitor))))
         (egaf-grid :width 'fill :cols (if (< width 600) 1 (if (< width 900) 2 3)) :gap 8.0
           (my/bear-egaf-monitor-item "CPU 使用率" (funcall fmt 'cpu "%") (funcall values 'cpu) "#c4a6ee")
           (my/bear-egaf-monitor-item "内存使用率" (funcall fmt 'memory "%") (funcall values 'memory) "#83c8bb")
           (my/bear-egaf-monitor-item "系统磁盘使用率" (funcall fmt 'disk "%") (funcall values 'disk) "#e6bd86")
           (my/bear-egaf-monitor-item "电池电量" (funcall fmt 'battery "%") (funcall values 'battery) "#e6bd86")
           (my/bear-egaf-monitor-item "系统负载 · 1分钟" (funcall fmt 'load "") (funcall values 'load) "#b7a9e5")
           (my/bear-egaf-monitor-item "占用最高进程" (if (and proc (numberp (alist-get 'cpu proc))) (format "%s %.1f%%" (or (alist-get 'name proc) "进程") (alist-get 'cpu proc)) "--") (funcall values 'process) "#d2a8dc")
           (my/bear-egaf-monitor-item "磁盘读写 MB/s" (if (and (numberp read-rate) (numberp write-rate)) (format "%.1f / %.1f" read-rate write-rate) "--") (mapcar (lambda (sample) (let ((r (alist-get 'disk-read sample)) (w (alist-get 'disk-write sample))) (and (numberp r) (numberp w) (+ r w)))) samples) "#e6bd86")
           (my/bear-egaf-monitor-item "网络下载 MB/s" (funcall fmt 'down "") (funcall values 'down) "#83c8bb")
           (my/bear-egaf-monitor-item "网络上传 MB/s" (funcall fmt 'up "") (funcall values 'up) "#8fbbe9"))
         (egaf-text "来源：mo status；显示最近采样，各图按自身峰值缩放。" :size 10.0 :color "#9390a4"))))
    ('help
     (egaf-vstack :width 'fill :gap 12.0
       (egaf-hstack :width 'fill :justify 'between :align 'center
         (egaf-text "常用快捷键" :size 15.0 :weight 'bold :color "#eeeaf2")
         (egaf-button "打开中文手册" :variant 'ghost :size 'xs
                      :on-click (lambda (_event) (call-interactively #'my/key-guide-open))))
       (egaf-grid :width 'fill :cols (if (< width 600) 1 2) :gap 8.0
         (egaf-text "C-c SPC    搜索与启动" :size 12.0 :color "#c4a6ee")
         (egaf-text "C-x 2 / 3    上下 / 左右分屏" :size 12.0 :color "#83c8bb")
         (egaf-text "C-Tab    切换缓冲区" :size 12.0 :color "#8fbbe9")
         (egaf-text "C-c h s    搜索快捷键" :size 12.0 :color "#e6bd86"))))
    (_ (my/bear-search-panel width))))

(defun my/bear-egaf-workbench (width)
  "生成 WIDTH 下的四入口单面板工作台。"
  (egaf-vstack :width 'fill :gap 10.0
    (egaf-hstack :width 'fill :justify 'between :align 'center
      (egaf-text "工作台" :size 17.0 :weight 'bold :color "#eeeaf2")
      (egaf-text "选择一项查看" :size 10.0 :color "#9693a7"))
    (egaf-grid :width 'fill :cols (if (< width 650) 2 4) :gap 8.0
      (my/bear-egaf-section-tab 'search "搜索与启动" "应用 · 文件 · 命令" "#c4a6ee")
      (my/bear-egaf-section-tab 'recent "最近文件" "继续上次工作" "#83c8bb")
      (my/bear-egaf-section-tab 'monitor "系统监控" "九项实时状态" "#8fbbe9")
      (my/bear-egaf-section-tab 'help "快捷键帮助" "中文手册与常用键" "#e6bd86"))
    (egaf-vstack :width 'fill :padding '(16 17) :gap 9.0
                 :bg "#191c25" :border "#303747" :border-width 1.0 :radius 15.0
      (my/bear-egaf-workbench-body width))))

(defun my/bear-egaf-render (_app _style width height)
  "按 WIDTH 和 HEIGHT 生成自适应 EGAF 首页。"
  (let* ((wide (>= width 760))
         (card-width (max 260.0 (min 1280.0 (- width 64.0))))
         (compact (< height 600))
         (bear-size (if compact 145.0 188.0))
         (fish-size (if compact 145.0 182.0))
         (load (condition-case nil (format "%.2f" (/ (float (car (load-average))) 100.0)) (error "--")))
         (iface (my/bear-system-value 'interface))
         (items (list (list "CPU 使用率" (my/bear-live-value 'cpu) "#c4a6ee")
                      (list "内存可用 · 估算" (my/bear-system-value 'memory) "#83c8bb")
                      (list "磁盘可用" (my/bear-system-value 'disk) "#e6bd86")
                      (list (if (equal iface "--") "本机 IPv4" (concat "本机 IPv4 · " iface)) (my/bear-system-value 'ip) "#8fbbe9")
                      (list "电池电量" (my/bear-system-value 'battery) "#e6bd86")
                      (list "系统运行" (my/bear-system-value 'uptime) "#d2a8dc")
                      (list "系统负载 · 1分钟" load "#b7a9e5")
                      (list "网络下载 ↓" (my/bear-live-value 'download) "#83c8bb")
                      (list "网络上传 ↑" (my/bear-live-value 'upload) "#8fbbe9"))))
    (egaf-box :width 'fill :height 'fill :bg "#111319" :align 'center :justify 'center
      (egaf-scroll :width card-width :height (max 80.0 (- height 24.0)) :show-scrollbar nil
        (egaf-vstack :width 'fill :padding '(16 4) :gap (if compact 10.0 16.0)
          (egaf-hstack :width 'fill :justify 'between :align 'center
            (egaf-vstack :gap 4.0
              (egaf-text "BEAR HOME   /   专注工作台" :size 11.0 :weight 'bold :color "#c4a6ee")
              (egaf-text "你好，今天也从容一点。" :size 20.0 :weight 'bold :color "#eeeaf2"))
            (egaf-vstack :align 'end :gap 2.0
              (egaf-text (format-time-string "%H:%M") :size (if compact 30.0 38.0) :color "#f3e8df")
              (egaf-text (my/bear-date-string) :size 11.0 :color "#a9a1b6")))
          (my/bear-egaf-walkway card-width)
          (if wide
              (egaf-hstack :width 'fill :gap 16.0 :align 'start
                (egaf-vstack :width (min 340.0 (* card-width 0.28)) :padding '(12 10) :gap 4.0 :align 'center
                             :bg "#1b1c26" :border "#303747" :border-width 1.0 :radius 18.0
                  (my/bear-egaf-music)
                  (my/bear-egaf-muyu fish-size))
                (egaf-vstack :flex 1.0 :gap 10.0
                  (egaf-hstack :width 'fill :justify 'between :align 'center
                    (egaf-text "此刻的状态" :size 17.0 :weight 'bold :color "#eeeaf2")
                    (egaf-text "实时状态" :size 11.0 :color "#83c8bb"))
                  (apply #'egaf-grid :width 'fill :cols 3 :gap 9.0
                         (mapcar (lambda (item) (apply #'my/bear-egaf-card item)) items))))
            (egaf-vstack :width 'fill :gap 10.0 :align 'center
              (my/bear-egaf-music)
              (my/bear-egaf-muyu fish-size)
              (egaf-text "系统概览" :size 15.0 :weight 'bold :color "#eeeaf2")
              (apply #'egaf-grid :width 'fill :cols (if (< width 430) 1 2) :gap 8.0
                     (mapcar (lambda (item) (apply #'my/bear-egaf-card item)) items))))
          (my/bear-egaf-workbench card-width))))))

(defun my/bear-egaf-draw-around (original &rest args)
  "EGAF 活跃时刷新图形，否则调用 ORIGINAL。"
  (if (my/bear-egaf-live-p)
      (condition-case err
          (progn
            (my/bear-refresh-system)
            (my/bear-live-start)
            (my/bear-egaf-record-sample)
            (egaf-refresh my/bear-egaf-app))
        (error (message "小熊主页刷新失败：%s" (error-message-string err))))
    (apply original args)))

(defun my/bear-egaf-animate-around (original &rest args)
  "音乐播放时更新 EGAF 画面；旧主页继续使用 ORIGINAL。"
  (if (my/bear-egaf-live-p)
      (progn (cl-incf my/bear-frame-number)
             (my/bear-rhythm-advance)
             (when (zerop (mod my/bear-frame-number 3))
               (ignore-errors (egaf-refresh my/bear-egaf-app))))
    (apply original args)))

(defun my/bear-egaf-attach ()
  "将 EGAF 挂载到可见的图形版小熊窗口。"
  (setq my/bear-egaf-mount-timer nil)
  (let* ((buffer (get-buffer my/bear-buffer-name))
         (window (and buffer (get-buffer-window buffer t))))
    (when (and (window-live-p window) (display-graphic-p (window-frame window))
               (not (my/bear-egaf-live-p)) (not my/bear-egaf-mounting)
               (not my/bear-egaf-failed))
      (let ((my/bear-egaf-mounting t))
        (condition-case err
            (progn
              (unless (require 'egaf nil t) (error "EGAF 尚未安装"))
              (unless (egfx-available-p 'gpu (window-frame window)) (error "GPU 后端不可用"))
              (with-current-buffer buffer
                (setq my/bear-egaf-app
                      (egaf-mount :name 'my-bear-home :buffer buffer :window window
                                  :width (window-body-width window t)
                                  :height (window-body-height window t)
                                  :backend 'gpu :key-mode 'emacs :render #'my/bear-egaf-render)))
              (unless (my/bear-egaf-live-p) (error "无法创建 GPU 画布"))
              (my/bear-refresh-system)
              (my/bear-live-start)
              (unless (timerp my/bear-egaf-motion-timer)
                (setq my/bear-egaf-motion-timer (run-with-timer 0 0.8 #'my/bear-egaf-motion-tick)))
              (egaf-refresh my/bear-egaf-app)
              (my/bear-egaf-sync))
          (error
           (when (and my/bear-egaf-app (fboundp 'egaf-unmount))
             (ignore-errors (egaf-unmount my/bear-egaf-app)))
           (setq my/bear-egaf-app nil my/bear-egaf-failed t)
           (message "EGAF 小熊暂不可用，已恢复原主页：%s" (error-message-string err))
           (my/bear-draw)))))))

(defvar my/bear-egaf-deduplicate-timer nil
  "用于合并重复 Bear 窗口的计时器。")

(defun my/bear-egaf-deduplicate-windows ()
  "在已有图形主页时，让其他 Bear 分屏恢复先前缓冲区。"
  (setq my/bear-egaf-deduplicate-timer nil)
  (when (my/bear-egaf-live-p)
    (let* ((buffer (get-buffer my/bear-buffer-name))
           (owner (egaf-app-window my/bear-egaf-app))
           (windows (and buffer (get-buffer-window-list buffer nil t))))
      (when (and (window-live-p owner) (memq owner windows))
        (dolist (window windows)
          (unless (eq window owner)
            (let* ((previous (seq-find
                              (lambda (entry)
                                (let ((candidate (car entry)))
                                  (and (buffer-live-p candidate)
                                       (not (eq candidate buffer))
                                       (not (string-prefix-p " " (buffer-name candidate))))))
                              (window-prev-buffers window)))
                   (replacement (or (car previous) (get-buffer-create "*scratch*"))))
              (let ((dedicated (window-dedicated-p window)))
                (unwind-protect
                    (progn
                      (when dedicated (set-window-dedicated-p window nil))
                      (set-window-buffer window replacement))
                  (when (and dedicated (window-live-p window))
                    (set-window-dedicated-p window dedicated)))))))))))

(defun my/bear-egaf-sync (&optional _frame)
  "小熊显示时挂载；隐藏时释放 GPU 资源。"
  (let ((window (get-buffer-window my/bear-buffer-name t)))
    ;; 画布所属窗口已经消失或不再显示小熊时，重新挂载到当前窗口。
    (when (and (my/bear-egaf-live-p)
               (let ((old (egaf-app-window my/bear-egaf-app)))
                 (or (not (window-live-p old))
                     (not (eq (window-buffer old) (get-buffer my/bear-buffer-name))))))
      (egaf-unmount my/bear-egaf-app)
      (setq my/bear-egaf-app nil))
    (cond
     ((and window (display-graphic-p (window-frame window)) (not my/bear-egaf-failed))
      (unless (or (my/bear-egaf-live-p) (timerp my/bear-egaf-mount-timer))
        (setq my/bear-egaf-mount-timer (run-with-idle-timer 0.15 nil #'my/bear-egaf-attach)))
      (when (and (my/bear-egaf-live-p)
                 (> (length (get-buffer-window-list (get-buffer my/bear-buffer-name) nil t)) 1)
                 (not (timerp my/bear-egaf-deduplicate-timer)))
        (setq my/bear-egaf-deduplicate-timer
              (run-with-idle-timer 0.01 nil #'my/bear-egaf-deduplicate-windows))))
     ((my/bear-egaf-live-p)
      (my/bear-search-stop)
      (cl-incf my/bear-search-generation)
      (egaf-unmount my/bear-egaf-app)
      (setq my/bear-egaf-app nil)))))

(defun my/bear-egaf-retry ()
  "重新尝试启用 EGAF 小熊图形主页。"
  (interactive)
  (setq my/bear-egaf-failed nil)
  (my/bear-egaf-attach))

(unless (advice-member-p #'my/bear-egaf-draw-around 'my/bear-draw)
  (advice-add 'my/bear-draw :around #'my/bear-egaf-draw-around))
(unless (advice-member-p #'my/bear-egaf-animate-around 'my/bear-animate)
  (advice-add 'my/bear-animate :around #'my/bear-egaf-animate-around))
(add-hook 'window-buffer-change-functions #'my/bear-egaf-sync)

(require 'init-bear-study)

(provide 'init-bear-egaf)
;;; init-bear-egaf.el ends here
