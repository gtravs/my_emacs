;;; remote-content-keys-tests.el --- Remote panel shortcuts -*- lexical-binding: t; -*-
(require 'ert)
(require 'dired)
(let ((file (expand-file-name "../lisp/core/init-ssh-workspace.el" (file-name-directory (or load-file-name buffer-file-name)))))
  (with-temp-buffer
    (insert-file-contents file)
    (goto-char (point-min))
    (condition-case nil
        (while t
          (let ((form (read (current-buffer))))
            (when (and (memq (car-safe form) '(defvar defun))
                       (memq (cadr form) '(my/ssh-workspace-web-mode-map my/ssh-transfer-mode-map
                                            my/ssh-workspace-install-content-keys)))
              (eval form t))))
      (end-of-file nil))))
(my/ssh-workspace-install-content-keys)
(ert-deftest remote-content-keys-match-sidebar ()
  (dolist (map (list my/ssh-workspace-web-mode-map my/ssh-transfer-mode-map))
    (dolist (pair '(("w" . my/ssh-workspace-web) ("t" . my/ssh-workspace-terminal)
                    ("e" . my/ssh-workspace-select-session) ("f" . my/ssh-workspace-files)
                    ("u" . my/ssh-workspace-upload) ("d" . my/ssh-workspace-download)))
      (should (eq (lookup-key map (kbd (car pair))) (cdr pair))))))
(ert-deftest remote-content-existing-web-keys-retained ()
  (should (eq (lookup-key my/ssh-workspace-web-mode-map (kbd "g")) 'my/ssh-workspace-refresh-services))
  (should (eq (lookup-key my/ssh-workspace-web-mode-map (kbd "p")) 'my/ssh-workspace-open-port))
  (should (eq (lookup-key my/ssh-workspace-web-mode-map (kbd "c")) 'my/ssh-workspace-connect-mesh)))
(ert-deftest remote-content-keys-do-not-change-editing-or-dired ()
  (with-temp-buffer
    (text-mode)
    (dolist (key '("w" "t" "e" "f" "u" "d"))
      (should (eq (key-binding (kbd key)) 'self-insert-command))))
  (should (eq (lookup-key dired-mode-map (kbd "d")) 'dired-flag-file-deletion))
  (should (eq (lookup-key dired-mode-map (kbd "u")) 'dired-unmark)))
(ert-run-tests-batch-and-exit)
