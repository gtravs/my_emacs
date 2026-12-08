;;; init-git.el --- Git 集成 -*- lexical-binding: t -*-

;;; Commentary:

;; Magit：C-x g 打开状态页。

;;; Code:

(use-package magit
  :ensure t
  :bind ("C-x g" . magit-status))

(provide 'init-git)
;;; init-git.el ends here
