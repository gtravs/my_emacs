;;; init-browse.el --- 用 Chrome 打开链接与搜索 -*- lexical-binding: t -*-

;;; Commentary:

;; 把 browse-url 指向 Google Chrome；找不到 Chrome 时回退默认浏览器。
;;   C-c b b  打开 URL
;;   C-c b g  Google 搜索
;;   C-c b u  打开光标处的 URL
;;   C-c b p  打开光标处 URL（at-point 版本）

;;; Code:

(defun my/has-chrome-p ()
  "检查 Google Chrome 是否已安装。"
  (or (file-exists-p "/Applications/Google Chrome.app")
      (file-exists-p "/Applications/Chrome.app")))

(defun my/browse-url-with-chrome (url &optional _)
  "用 Google Chrome 打开 URL。"
  (if (my/has-chrome-p)
      (progn
        (message "正在用 Google Chrome 打开: %s" url)
        (shell-command (format "open -a \"Google Chrome\" \"%s\"" url)))
    (message "Google Chrome 未找到，使用默认浏览器")
    (browse-url-default-browser url)))

;;;###autoload
(defun my/browse-url-google-search (search-term)
  "用 Google Chrome 搜索 SEARCH-TERM。"
  (interactive "s搜索内容: ")
  (browse-url (concat "https://www.google.com/search?q="
                      (url-hexify-string search-term))))

;;;###autoload
(defun my/browse-url-current-url ()
  "用 Google Chrome 打开当前光标处的 URL。"
  (interactive)
  (browse-url-at-point))

(use-package browse-url
  :ensure nil
  :config
  (setq browse-url-browser-function #'my/browse-url-with-chrome))

(global-set-key (kbd "C-c b b") #'browse-url)
(global-set-key (kbd "C-c b g") #'my/browse-url-google-search)
(global-set-key (kbd "C-c b u") #'my/browse-url-current-url)
(global-set-key (kbd "C-c b p") #'browse-url-at-point)

(provide 'init-browse)
;;; init-browse.el ends here
