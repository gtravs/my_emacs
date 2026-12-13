;;; init-server.el --- Reuse the running Emacs from the terminal -*- lexical-binding: t -*-
;;; Code:
(require 'server)
(defun my/start-emacs-server ()
  "在 GUI 中启动默认 server，不影响 ec 的终端实例。"
  (unless (or noninteractive (not (display-graphic-p)) (server-running-p))
    (condition-case err
        (server-start)
      (error (message "Emacs server 启动失败：%s" (error-message-string err))))))
(add-hook 'emacs-startup-hook #'my/start-emacs-server)
(provide 'init-server)
;;; init-server.el ends here
