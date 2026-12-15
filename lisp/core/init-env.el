;;; init-env.el --- 运行环境：包管理、PATH、代理、缓存 -*- lexical-binding: t -*-

;;; Commentary:

;; 这里只处理“Emacs 如何获得能力”，不放界面与按键：
;;   - macOS 下的原生编译参数
;;   - package.el 软件源与 use-package
;;   - 从登录 Shell（fish）继承 PATH 与常用变量
;;   - HTTP(S) 代理
;;   - 备份 / 自动保存 / GC 等运行期设置
;;
;; 想改包源、代理或备份策略，只需要看这个文件。

;;; Code:

(require 'subr-x)

;; ===========================================================================
;; macOS：原生编译
;; 仅为 Emacs 本机编译指定兼容的最低系统版本，不改变 shell 中 gcc/clang 的目标。
;; ===========================================================================
(defvar native-comp-driver-options)

(when (and (eq system-type 'darwin)
           (>= emacs-major-version 31)
           (fboundp 'native-comp-available-p)
           (native-comp-available-p))
  (require 'comp)
  (add-to-list 'native-comp-driver-options "-mmacosx-version-min=15.0"))

;; 原生编译：第三方包缺少可选依赖时会刷一串 native-compiler 警告（⛔ Warning），
;; 这里不报告这些告警；输出仍保留在 *Async-native-compile-log* 里可查。
;; 并发降到 2，避免编译时抢占 CPU 造成输入卡顿。
(when (require 'comp-run nil t)
  (setq native-comp-async-report-warnings-errors nil
        native-comp-async-jobs-number 2))

;; macOS 上字体缓存压缩会造成周期性输入卡顿，用内存换流畅。
(setq inhibit-compacting-font-caches t)

;; ===========================================================================
;; 软件源与 use-package
;; ===========================================================================
(require 'package)
(setq package-archives
      '(("gnu"    . "https://elpa.gnu.org/packages/")
        ("melpa"  . "https://melpa.org/packages/")
        ("nongnu" . "https://elpa.nongnu.org/nongnu/")
        ("org"    . "https://orgmode.org/elpa/")
        ("egfx"   . "https://emacs-gfx.github.io/packages/")
        ("etaf"   . "https://etaf.top/packages/")))

(package-initialize)

;; Emacs 29+ 自带 use-package；没有时才从 ELPA 安装。
(unless (require 'use-package nil t)
  (message "正在安装 use-package ...")
  (package-refresh-contents)
  (package-install 'use-package)
  (require 'use-package))
(setq use-package-always-ensure t  ; 声明的包不存在时自动安装
      use-package-verbose t)       ; 想看启动细节保持 t，想安静改成 nil

;; ===========================================================================
;; 代理：本机 Clash / Surge 等
;; 只在这里改一次，下面自动同步给 url.el、package 与子进程。
;; ===========================================================================
(defcustom my/proxy-url "http://127.0.0.1:7897"
  "本机 HTTP(S) 代理地址；设为 nil 表示直连。"
  :type '(choice (const :tag "直连" nil) string)
  :group 'environment)

(defcustom my/no-proxy-regexp
  "^\\(localhost\\|127\\.0\\.0\\.1\\|10\\..*\\|192\\.168\\..*\\)"
  "不走代理的主机匹配式。"
  :type 'regexp
  :group 'environment)

(when my/proxy-url
  (setq url-proxy-services `(("no_proxy" . ,my/no-proxy-regexp)
                             ("http"     . ,(string-remove-prefix "http://" my/proxy-url))
                             ("https"    . ,(string-remove-prefix "http://" my/proxy-url))))
  (setenv "http_proxy" my/proxy-url)
  (setenv "https_proxy" my/proxy-url))

;; ===========================================================================
;; 从登录 Shell 继承环境变量
;; GUI 启动的 Emacs 拿不到 fish 配置里的 PATH / 变量，这里显式同步。
;; ===========================================================================
(use-package exec-path-from-shell
  :ensure t
  :config
  (when (or (daemonp) (memq window-system '(mac ns x)))
    (setq exec-path-from-shell-variables
          '("PATH" "MANPATH"
            "CARGO_HOME" "RUSTUP_HOME" "JENV_ROOT"
            "SSH_AUTH_SOCK" "LANG" "LC_CTYPE"
            ;; 本机 AI 工具使用的密钥，由 shell 配置导出
            "ARK_API_KEY" "DEEPSEEK_API_KEY"))
    (setq exec-path-from-shell-shell-name "fish")
    (exec-path-from-shell-initialize)))

;; ===========================================================================
;; 临时文件不污染项目目录
;; ===========================================================================
(use-package no-littering
  :ensure t
  :config
  ;; 与下方备份目录保持一致：var/auto-save/
  (setq auto-save-file-name-transforms
        `((".*" ,(no-littering-expand-var-file-name "auto-save/") t))))

(let ((backup-dir   (expand-file-name "var/backups/"   user-emacs-directory))
      (autosave-dir (expand-file-name "var/auto-save/" user-emacs-directory)))
  (make-directory backup-dir t)
  (make-directory autosave-dir t)
  (setq backup-directory-alist          `(("." . ,backup-dir))
        auto-save-file-name-transforms  `((".*" ,autosave-dir t))
        make-backup-files               t
        version-control                 t
        kept-new-versions               10
        kept-old-versions               2
        delete-old-versions             t
        auto-save-default               t
        create-lockfiles                t))

;; 空闲时保存到原文件；保留 Emacs 单独的崩溃恢复文件和版本备份。
(defun my/auto-save-visited-safe-p ()
  "文件未被外部修改时才允许自动保存，避免覆盖外部变更。"
  (and buffer-file-name
       (not buffer-read-only)
       (condition-case nil
           (verify-visited-file-modtime (current-buffer))
         (file-error nil))))

(setq auto-save-visited-interval 5
      auto-save-visited-predicate #'my/auto-save-visited-safe-p)
(auto-save-visited-mode 1)

;; ===========================================================================
;; 性能：GC 与进程读取
;; ===========================================================================
(setq gc-cons-threshold 80000000   ; 80MB
      gc-cons-percentage 0.1)
;; LSP / 编译进程一次可读入更多输出，减少卡顿。
(setq read-process-output-max (* 1024 1024))

(defun my/minibuffer-setup-hook ()
  "补全时临时提高 GC 阈值，输入更流畅。"
  (setq gc-cons-threshold 400000000))

(defun my/minibuffer-exit-hook ()
  "退出补全后恢复常规 GC 阈值。"
  (setq gc-cons-threshold 80000000))

(add-hook 'minibuffer-setup-hook #'my/minibuffer-setup-hook)
(add-hook 'minibuffer-exit-hook  #'my/minibuffer-exit-hook)

(provide 'init-env)
;;; init-env.el ends here
