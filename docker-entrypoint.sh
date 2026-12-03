#!/bin/sh
# 官方镜像基座：业务镜像/挂载可能用原始 base-nginx.conf 覆盖 /etc/nginx/nginx.conf，
# 导致 headers-more 动态模块未加载（unknown directive "more_clear_headers"）。
# 启动时检查实际使用的配置，缺少 load_module / user 时自动补到文件开头。
set -e

MODULE=/usr/lib/tengine/modules/ngx_http_headers_more_filter_module.so
MODULE_LINE="load_module $MODULE;"
MODULE_RE='^[[:space:]]*load_module[[:space:]].*ngx_http_headers_more_filter_module\.so'
USER_RE='^[[:space:]]*user[[:space:]]'

fix_conf() {
    conf="$1"
    [ -n "$conf" ] || return 0
    [ -f "$conf" ] || return 0

    add_module=0
    add_user=0
    grep -Eq "$MODULE_RE" "$conf" || add_module=1
    grep -Eq "$USER_RE" "$conf" || add_user=1
    [ "$add_module" -eq 0 ] && [ "$add_user" -eq 0 ] && return 0

    tmp="$(mktemp)"
    {
        [ "$add_module" -eq 1 ] && echo "$MODULE_LINE"
        [ "$add_user" -eq 1 ] && echo "user nginx;"
        cat "$conf"
    } > "$tmp"

    if ! cat "$tmp" > "$conf" 2>/dev/null; then
        echo "entrypoint: 配置不可写，请在 $conf 开头手工加入：" >&2
        [ "$add_module" -eq 1 ] && echo "  $MODULE_LINE" >&2
        [ "$add_user" -eq 1 ] && echo "  user nginx;" >&2
        rm -f "$tmp"
        return 1
    fi
    rm -f "$tmp"
}

# 默认配置路径（编译内置的 conf 路径与兼容路径）
fix_conf /etc/tengine/tengine.conf
fix_conf /etc/nginx/nginx.conf

# 命令行 -c 指定的配置
prev=""
for arg in "$@"; do
    if [ "$prev" = "-c" ]; then
        fix_conf "$arg"
    fi
    case "$arg" in
        -c*) fix_conf "${arg#-c}" ;;
    esac
    prev="$arg"
done

exec "$@"
