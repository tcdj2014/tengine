#!/bin/sh
# 官方镜像基座：业务镜像/挂载可能用原始 base-nginx.conf 覆盖配置，
# 导致 headers-more 未加载、variables_hash 过小等问题。
# 启动时检查实际使用的配置并修正，然后 exec 原命令。
set -e

MODULE=/usr/lib/tengine/modules/ngx_http_headers_more_filter_module.so
MODULE_LINE="load_module $MODULE;"
MODULE_RE='^[[:space:]]*load_module[[:space:]].*ngx_http_headers_more_filter_module\.so'
USER_RE='^[[:space:]]*user[[:space:]]'

fix_conf() {
    conf="$1"
    [ -n "$conf" ] || return 0
    [ -f "$conf" ] || return 0

    tmp="$(mktemp)"

    # 1) 补 headers-more 与 user
    add_module=0
    add_user=0
    grep -Eq "$MODULE_RE" "$conf" || add_module=1
    grep -Eq "$USER_RE" "$conf" || add_user=1
    {
        [ "$add_module" -eq 1 ] && echo "$MODULE_LINE"
        [ "$add_user" -eq 1 ] && echo "user nginx;"
        cat "$conf"
    } > "$tmp"

    # 2) variables_hash_max_size：缺失则补，存在但小于 2048 则提高
    if grep -Eq '^[[:space:]]*variables_hash_max_size[[:space:]]+' "$tmp"; then
        awk '$1 == "variables_hash_max_size" {
                 v = $2;
                 sub(/;.*/, "", v);
                 sub(/\r/, "", v);
                 if ((v + 0) < 2048) {
                     print "    variables_hash_max_size 2048;";
                     next;
                 }
             }
             { print }' "$tmp" > "$tmp.2"
        mv "$tmp.2" "$tmp"
    else
        awk '!done && ($1 == "http" || $1 == "http{") {
                 print;
                 print "    variables_hash_max_size 2048;";
                 done=1;
                 next;
             }
             { print }' "$tmp" > "$tmp.2"
        mv "$tmp.2" "$tmp"
    fi

    if ! grep -Eq '^[[:space:]]*variables_hash_max_size[[:space:]]+' "$tmp"; then
        echo "entrypoint: 未找到 http 块，无法补 variables_hash_max_size: $conf" >&2
    fi

    # 4) 有变化才写回；只读配置给出明确提示
    if ! cmp -s "$tmp" "$conf"; then
        if ! cat "$tmp" > "$conf" 2>/dev/null; then
            echo "entrypoint: 配置不可写，请在 $conf 中确认包含：" >&2
            echo "  $MODULE_LINE" >&2
            echo "  user nginx;" >&2
            echo "  variables_hash_max_size 2048;" >&2
            rm -f "$tmp"
            return 1
        fi
    fi
    rm -f "$tmp"
}

# 默认配置路径（编译内置的 conf 路径与兼容路径）
fix_conf /etc/tengine/tengine.conf
fix_conf /etc/nginx/nginx.conf

# 命令行 -c 指定的配置
effective_conf=/etc/tengine/tengine.conf
prev=""
for arg in "$@"; do
    if [ "$prev" = "-c" ] && [ -n "$arg" ]; then
        effective_conf="$arg"
        fix_conf "$arg"
    fi
    case "$arg" in
        -c?*) effective_conf="${arg#-c}"; fix_conf "$effective_conf" ;;
    esac
    prev="$arg"
done

# 官方镜像的临时目录可能由 tengine 用户创建；按实际运行用户统一属主
worker_user=nginx
if [ -f "$effective_conf" ]; then
    u=$(awk '$1 == "user" { print $2; exit }' "$effective_conf" | tr -d ';')
    [ -n "$u" ] && worker_user="$u"
fi
if [ "$(id -u)" = "0" ]; then
    chown -R "$worker_user" /var/cache/tengine /var/cache/nginx 2>/dev/null || true
fi

# 受限运行环境（seccomp 等）可能拦截 pwrite64，nginx 写 pid 会 EPERM。
# 仅对 nginx/tengine 进程加载 shim，避免影响业务镜像中的其他二进制。
case "${1##*/}" in
    nginx|tengine)
        if [ -f /usr/local/lib/libpwrite_shim.so ]; then
            LD_PRELOAD="/usr/local/lib/libpwrite_shim.so${LD_PRELOAD:+:$LD_PRELOAD}"
            export LD_PRELOAD
        fi
        ;;
esac

exec "$@"
