;;; init-project.el --- 使用 Emacs 内置项目功能 -*- lexical-binding: t; -*-
;;; Commentary:
;; 优先识别版本控制项目；非版本控制目录根据常见项目标记识别。
;;; Code:
(require 'project)
(require 'seq)

;; 如果正在重载旧配置，关闭已启用的 Projectile 全局模式。
(when (and (boundp 'projectile-mode) projectile-mode (fboundp 'projectile-mode))
  (projectile-mode -1))

(defcustom my/project-root-markers
  '(".project" ".projectile" "Cargo.toml" "go.mod" "pyproject.toml"
    "package.json" "CMakeLists.txt")
  "非版本控制项目使用的根目录标记。"
  :type '(repeat string) :group 'project)

(defun my/project-try-markers (directory)
  "以 DIRECTORY 的最近项目标记为根，返回内置项目实例。"
  (when-let* ((root (locate-dominating-file
                     directory
                     (lambda (dir)
                       (seq-some (lambda (marker)
                                   (file-exists-p (expand-file-name marker dir)))
                                 my/project-root-markers)))))
    (cons 'transient root)))

;; 放在 VC 检测之后，避免子目录的 package.json 覆盖 Git 项目根目录。
(add-hook 'project-find-functions #'my/project-try-markers t)

(defun my/project-root-or-directory ()
  "返回当前项目根目录；不属于项目时返回当前目录。"
  (if-let* ((project (project-current nil)))
      (project-root project)
    default-directory))

(provide 'init-project)
;;; init-project.el ends here
