;;; init-project.el --- 项目识别与切换 -*- lexical-binding: t -*-

;;; Commentary:

;; Projectile 负责项目根目录识别与项目内查找；
;; 工作入口（文件 / 项目 / 终端…）在 init-shell.el。

;;; Code:

(use-package projectile
  :ensure t
  :config
  (projectile-mode +1)
  ;; 项目搜索路径：只在这里加自己的代码目录。
  (setq projectile-project-search-path '("~/Sec/Code/"))
  (setq projectile-project-root-functions
        '(projectile-root-local
          projectile-root-marked
          projectile-root-bottom-up
          projectile-root-top-down
          projectile-root-top-down-recurring))
  (add-to-list 'projectile-project-root-files-bottom-up "Cargo.toml")
  ;; 性能优化：优先使用 fd
  (setq projectile-indexing-method 'alien)
  (when (executable-find "fd")
    (setq projectile-generic-command "fd . -0 --type f --color=never")))

;; M-p：项目内找文件
(define-key projectile-mode-map (kbd "M-p") #'projectile-find-file)

(provide 'init-project)
;;; init-project.el ends here
