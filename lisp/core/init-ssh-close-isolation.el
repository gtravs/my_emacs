;;; init-ssh-close-isolation.el --- Scope C-q to remote workspace -*- lexical-binding: t; -*-
(require 'cl-lib)
(defvar my/ssh-close-isolation-active nil)
(defun my/ssh-close-remote-buffer-p (buffer)
  (and (buffer-live-p buffer)
       (with-current-buffer buffer
         (or (bound-and-true-p my/ssh-group-member)
             (member (buffer-name) (list my/ssh-workspace-web-buffer my/ssh-workspace-transfers-buffer my/ssh-workspace-sidebar-buffer))))))
(defun my/ssh-close-sidebar-window ()
  (get-buffer-window my/ssh-workspace-sidebar-buffer (selected-frame)))
(defun my/ssh-close-normal-fallback ()
  (cl-find-if (lambda (buffer)
                (and (buffer-live-p buffer) (not (minibufferp buffer))
                     (not (string-prefix-p " " (buffer-name buffer)))
                     (not (my/ssh-close-remote-buffer-p buffer))))
              (buffer-list)))
(defun my/ssh-close-next-buffer (window closed)
  "Choose another remote workspace tab or directory for WINDOW."
  (with-selected-window window
    (let* ((tabs (and (bound-and-true-p tab-line-mode)
                      (functionp tab-line-tabs-function)
                      (condition-case nil (funcall tab-line-tabs-function) (error nil))))
           (host my/ssh-workspace-host)
           (candidates (append tabs (buffer-list))))
      (cl-find-if
       (lambda (candidate)
         (and (buffer-live-p candidate) (not (eq candidate closed))
              (with-current-buffer candidate
                (let* ((remote (and default-directory (file-remote-p default-directory 'host)))
                       (user (and remote (file-remote-p default-directory 'user))))
                  (and remote (bound-and-true-p my/ssh-group-member)
                       (or buffer-file-name (derived-mode-p 'dired-mode))
                       (equal host (concat (if user (concat user "@") "") remote)))))))
       candidates))))

(defun my/ssh-close-isolated (original &rest args)
  "Keep C-q fallback within the current remote or ordinary view."
  (if (or my/ssh-close-isolation-active (not (memq this-command '(my-ultimate-kill-buffer-and-window my/term-close egfx-browser-close))))
      (apply original args)
    (let* ((my/ssh-close-isolation-active t)
           (window (selected-window)) (buffer (current-buffer))
           (sidebar (my/ssh-close-sidebar-window))
           (remote (my/ssh-close-remote-buffer-p buffer)))
      (cond
       ((and sidebar (eq window sidebar))
        (if (fboundp 'my/ssh-group-close) (my/ssh-group-close)
          (message "远程侧栏属于工作台，请使用工作台关闭命令")))
       ((and sidebar remote (eq window my/ssh-workspace-window))
        (if (member (buffer-name buffer) (list my/ssh-workspace-web-buffer my/ssh-workspace-transfers-buffer))
            (my/ssh-workspace-web)
          (let ((next (my/ssh-close-next-buffer window buffer)))
            ;; Close only this buffer; kill-buffer runs the usual queries for
            ;; unsaved file contents and active processes.
            (when (and (kill-buffer buffer) (window-live-p window))
              (if (buffer-live-p next)
                  (progn (set-window-buffer window next)
                         (when (boundp 'my/ssh-group-last-buffer)
                           (setq my/ssh-group-last-buffer next))
                         (when (fboundp 'my/dired-sync-paired-directory) (my/dired-sync-paired-directory window))
                         (my/ssh-workspace-schedule-graphics))
                (with-selected-window window (my/ssh-workspace-web)))))))
       (t
        ;; A normal window can coexist with the workspace; closing it must
        ;; not detach the workspace sidebar from its content.
        (prog1 (apply original args)
          (when (and (window-live-p window)
                     (my/ssh-close-remote-buffer-p (window-buffer window)))
            (let ((fallback (my/ssh-close-normal-fallback)))
              (when fallback (set-window-buffer window fallback))))))))))
(dolist (command '(my-ultimate-kill-buffer-and-window my/term-close egfx-browser-close))
  (when (fboundp command)
    (unless (advice-member-p #'my/ssh-close-isolated command)
      (advice-add command :around #'my/ssh-close-isolated))))
(with-eval-after-load 'ghostel
  (unless (advice-member-p #'my/ssh-close-isolated 'my/term-close)
    (advice-add 'my/term-close :around #'my/ssh-close-isolated)))
(with-eval-after-load 'egfx-browser
  (unless (advice-member-p #'my/ssh-close-isolated 'egfx-browser-close)
    (advice-add 'egfx-browser-close :around #'my/ssh-close-isolated)))
(provide 'init-ssh-close-isolation)
