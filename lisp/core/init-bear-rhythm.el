;;; init-bear-rhythm.el --- Local audio-driven Bear animation -*- lexical-binding: t; -*-
(require 'json)
(require 'cl-lib)
(defvar my/bear-rhythm-process nil)
(defvar my/bear-rhythm-last-start 0.0)
(defvar my/bear-rhythm-level nil)
(defvar my/bear-rhythm-baseline nil)
(defvar my/bear-rhythm-last-beat nil)
(defvar my/bear-rhythm-last-sound nil)
(defvar my/bear-rhythm-seen-sound nil)
(defvar my/bear-rhythm-audio-available my/bear-rhythm-seen-sound "音频分析器曾成功收到声音。")
(defvar my/bear-rhythm-bpm 100.0)
(defvar my/bear-rhythm-phase 0.0)
(defvar my/bear-rhythm-last-frame nil)

(defun my/bear-rhythm-playing-p ()
  "Whether music is playing, using local audio levels when available."
  (and (eq (alist-get 'music my/bear-live-data) t)
       (or (not my/bear-rhythm-audio-available)
           (and my/bear-rhythm-last-sound
                (< (- (float-time) my/bear-rhythm-last-sound) 1.5)))))

(defun my/bear-rhythm-observe (db now)
  "Estimate tempo from a local RMS sample DB at time NOW."
  (when (and (numberp db) (numberp now))
    (when (> db -55.0)
      (setq my/bear-rhythm-last-sound now my/bear-rhythm-seen-sound t
            my/bear-rhythm-audio-available t))
    (let* ((previous (or my/bear-rhythm-level db))
           (baseline (or my/bear-rhythm-baseline db))
           (hit (and (> db -55.0) (> (- db baseline) 4.0)
                     (> (- db previous) 1.0)
                     (or (null my/bear-rhythm-last-beat)
                         (> (- now my/bear-rhythm-last-beat) 0.32)))))
      (when hit
        (when my/bear-rhythm-last-beat
          (let ((gap (- now my/bear-rhythm-last-beat)))
            (when (and (> gap 0.32) (< gap 1.5))
              (let ((bpm (/ 60.0 gap)))
                (while (< bpm 65.0) (setq bpm (* bpm 2)))
                (while (> bpm 180.0) (setq bpm (/ bpm 2)))
                (setq my/bear-rhythm-bpm (+ (* 0.75 my/bear-rhythm-bpm) (* 0.25 bpm)))))))
        (setq my/bear-rhythm-last-beat now))
      (setq my/bear-rhythm-level db
            my/bear-rhythm-baseline (+ (* 0.9 baseline) (* 0.1 db))))))

(defun my/bear-rhythm-advance ()
  "Advance dance phase at the estimated tempo without jumping on tempo changes."
  (let* ((now (float-time))
         (elapsed (if my/bear-rhythm-last-frame
                      (min 0.2 (max 0.0 (- now my/bear-rhythm-last-frame))) 0.0)))
    (setq my/bear-rhythm-last-frame now)
    (when (my/bear-rhythm-playing-p)
      (setq my/bear-rhythm-phase
            (mod (+ my/bear-rhythm-phase (* elapsed (/ my/bear-rhythm-bpm 60.0) 2.0 float-pi))
                 (* 2.0 float-pi))))))

(defun my/bear-rhythm-stop ()
  "Stop local audio analysis and forget audio-derived state."
  (when (process-live-p my/bear-rhythm-process) (delete-process my/bear-rhythm-process))
  (setq my/bear-rhythm-process nil my/bear-rhythm-level nil my/bear-rhythm-baseline nil
        my/bear-rhythm-last-beat nil my/bear-rhythm-last-sound nil
        my/bear-rhythm-seen-sound nil my/bear-rhythm-last-frame nil
        my/bear-rhythm-last-start 0.0))

(defun my/bear-rhythm-sync (&rest _ignored)
  "Run the local analyzer only while Bear is visible and a music app plays."
  (if (and (eq (alist-get 'music my/bear-live-data) t)
           (get-buffer-window my/bear-buffer-name t) (eq system-type 'darwin))
      (unless (or (process-live-p my/bear-rhythm-process)
                  (< (- (float-time) my/bear-rhythm-last-start) 30))
        (let ((script (expand-file-name "scripts/bear-rhythm-start.sh" user-emacs-directory))
              (pending ""))
          (when (file-readable-p script)
            (setq my/bear-rhythm-last-start (float-time))
            (setq my/bear-rhythm-process
                  (make-process :name "bear-rhythm" :buffer nil :noquery t :connection-type 'pipe
                    :command (list "/bin/sh" script (expand-file-name user-emacs-directory))
                    :filter (lambda (_process chunk)
                              (setq pending (concat pending chunk))
                              (let ((lines (split-string pending "\n")))
                                (setq pending (car (last lines)))
                                (dolist (line (butlast lines))
                                  (condition-case nil
                                      (let ((sample (json-parse-string line :object-type 'alist)))
                                        (pcase (alist-get 'event sample)
                                          ("level" (my/bear-rhythm-observe (alist-get 'dbfs sample) (float-time)))
                                          ("outputDeviceChanged"
                                           (run-at-time 0 nil #'my/bear-rhythm-restart))))
                                    (error nil))))))))))
    (my/bear-rhythm-stop)))

(defun my/bear-rhythm-restart ()
  "Recreate the tap after the default sound output changes."
  (my/bear-rhythm-stop)
  (my/bear-rhythm-sync))

(defun my/bear-rhythm-status ()
  "Report the local Bear rhythm analyzer status."
  (interactive)
  (message "%s"
           (cond
            ((not (eq (alist-get 'music my/bear-live-data) t)) "小熊节拍：等待音乐播放")
            ((not (process-live-p my/bear-rhythm-process)) "小熊节拍：分析器未运行，请检查编译器和系统音频权限")
            ((not my/bear-rhythm-audio-available) "小熊节拍：尚未收到声音；请检查系统音频权限、输出设备及音量")
            ((not (my/bear-rhythm-playing-p)) "小熊节拍：声音已暂停")
            (t (format "小熊节拍：正在本机分析，估计 %.0f BPM" my/bear-rhythm-bpm)))))

(unless (advice-member-p #'my/bear-rhythm-sync 'my/bear-sync-animation)
  (advice-add 'my/bear-sync-animation :after #'my/bear-rhythm-sync))
(unless (advice-member-p #'my/bear-rhythm-stop 'my/bear-live-stop)
  (advice-add 'my/bear-live-stop :after #'my/bear-rhythm-stop))
(provide 'init-bear-rhythm)
;;; init-bear-rhythm.el ends here
