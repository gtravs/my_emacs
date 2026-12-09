;;; init-debug.el --- 调试：dap-mode -*- lexical-binding: t -*-

;;; Commentary:

;; dap-mode 按需加载：只有真正执行调试命令时才启动，避免它在启动阶段
;; 连带加载 lsp-mode 库。
;;   M-x dap-debug        选择/启动调试配置
;;   M-x dap-hydra        调试控制面板
;;   M-x dap-mode         手动为当前缓冲区启用调试集成
;;
;; 需要 lsp-mode 库（dap-mode 的依赖），但不会启动任何 lsp-mode 客户端。

;;; Code:

(use-package dap-mode
  :ensure t
  :commands (dap-mode dap-debug dap-hydra dap-ui-mode)
  :config
  ;; C/C++/Rust 常用后端
  (require 'dap-gdb-lldb)
  (dap-ui-mode 1))

(provide 'init-debug)
;;; init-debug.el ends here
