function emacs --description '优先在已运行的 Emacs 中打开文件；--new 启动新实例'
    set -l gui /Applications/Emacs.app/Contents/MacOS/Emacs
    if set -q EMACS_GUI_EXECUTABLE
        set gui "$EMACS_GUI_EXECUTABLE"
    end
    if not test -x "$gui"
        echo "找不到图形版 Emacs：$gui" >&2
        return 1
    end

    # 保留需要原始 Emacs 参数处理、前台输出或终端界面的调用。
    if contains -- --version $argv; or contains -- --help $argv; or contains -- --batch $argv; or contains -- -nw $argv; or contains -- --no-window-system $argv; or contains -- -Q $argv; or contains -- --quick $argv; or contains -- --daemon $argv; or contains -- --fg-daemon $argv
        command "$gui" $argv
        return $status
    end

    set -l force_new 0
    if contains -- --new $argv
        set force_new 1
        set -e argv[(contains -i -- --new $argv)]
    end
    # 带非文件选项的调用交给 Emacs 原生命令处理。
    for arg in $argv
        if string match -q -- '-*' "$arg"
            set force_new 1
            break
        end
    end

    if test $force_new -eq 0; and command -q emacsclient
        if test (count $argv) -gt 0
            if command emacsclient --no-wait -- $argv 2>/dev/null
                return 0
            end
        else
            if command emacsclient --eval '(progn (select-frame-set-input-focus (selected-frame)) t)' >/dev/null 2>&1
                return 0
            end
        end
    end

    # 未检测到可用 server 或明确指定 --new，启动新 GUI 实例。
    command "$gui" $argv >/dev/null 2>&1 &
    disown $last_pid
end
