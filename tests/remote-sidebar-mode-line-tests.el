;;; remote-sidebar-mode-line-tests.el --- Sidebar mode-line integration -*- lexical-binding: t; -*-
(require 'ert)
(require 'face-remap)
(defvar my/ssh-workspace-sidebar-buffer " *sidebar-mode-line-test*")
(defvar-local my/ssh-sidebar-mode-line-remap nil)
(defvar-local my/ssh-sidebar-mode-line-state nil)
(with-temp-buffer
  (insert-file-contents (expand-file-name "../lisp/core/init-ssh-workspace.el" (file-name-directory (or load-file-name buffer-file-name))))
  (goto-char (point-min))
  (condition-case nil
      (while t (let ((form (read (current-buffer))))
                 (when (and (eq (car-safe form) 'defun) (eq (cadr form) 'my/ssh-workspace-sync-sidebar-mode-line))
                   (eval form t))))
    (end-of-file nil)))
(ert-deftest sidebar-follows-adjacent-content-face ()
  (save-window-excursion
    (delete-other-windows)
    (let* ((content (selected-window))
           (buffer (get-buffer-create my/ssh-workspace-sidebar-buffer))
           (sidebar (display-buffer-in-side-window buffer '((side . left) (window-width . 12)))))
      (unwind-protect
          (progn
            (select-window content)
            (my/ssh-workspace-sync-sidebar-mode-line (selected-frame))
            (with-current-buffer buffer
              (should (eq my/ssh-sidebar-mode-line-state 'neighbor-selected))
              (should (assq 'mode-line-inactive face-remapping-alist)))
            (select-window sidebar)
            (my/ssh-workspace-sync-sidebar-mode-line (selected-frame))
            (with-current-buffer buffer
              (should (eq my/ssh-sidebar-mode-line-state 'sidebar-selected))
              (should (assq 'mode-line face-remapping-alist))
              (should-not (assq 'mode-line-inactive face-remapping-alist))))
        (when (buffer-live-p buffer) (kill-buffer buffer))))))
(ert-run-tests-batch-and-exit)
