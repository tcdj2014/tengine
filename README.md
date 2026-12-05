# tengine

基于 `alpine` 从源码编译 [alibaba/tengine](https://github.com/alibaba/tengine)，产出基础镜像 `tengine:latest`（版本标签 `tengine:<tag>`），
供业务镜像 `FROM` 二次封装（静态资源、反代配置等）。
另提供基于官方 `ghcr.io/alibaba/tengine` 镜像的兼容构建，见[基于官方镜像构建](#基于官方镜像构建可选)。

已编译模块（见 `Dockerfile` 中的 `CONFIG`）：

- `ngx_http_upstream_check_module` 健康检查
- `headers-more-nginx-module 0.42`（`more_clear_headers` 等）
- `ngx_http_upstream_session_sticky_module` 会话保持
- 常规 http/stream/mail 模块 + xslt / image_filter / geoip / stream_geoip 动态模块

`TENGINE_VERSION` 构建参数留空时，自动取 GitHub 最新 **正式** release（prerelease 不会被选中）。
CI 中：

- 推 tag 时，tag 名必须与上游 tengine 版本号一致（如 `3.2.0-rc6`），同时作为镜像标签和源码版本；上游不存在该 tag 时构建直接失败
- 仅当 tag 与上游最新正式 release（`releases/latest`）一致时才推送 `tengine:latest`；rc 等其余 tag 只推 `tengine:<tag>`
- 手动触发时没有版本号，编译上游最新正式 release

需要固定版本时也可本地构建传 `--build-arg`。

## 镜像内容

| 项 | 值 |
| --- | --- |
| 基础镜像 | `alpine:3.24` |
| 可执行文件 | `/usr/sbin/nginx`、`/usr/sbin/nginx-debug` |
| 主配置 | `/etc/nginx/nginx.conf`（由 `base-nginx.conf` 覆盖） |
| 站点配置目录 | `/etc/nginx/conf.d/`（`WORKDIR` 所在，`base-proxy.conf` 在此） |
| 动态模块 | `/usr/lib/nginx/modules/`（xslt / image_filter / geoip / stream_geoip） |
| 运行用户 | `nginx:nginx`；另建 `www-data`（uid 82） |
| 端口 | `80`、`443` |
| 日志 | access / error 软链到 stdout / stderr，交给容器日志驱动 |
| 额外依赖 | `tzdata`、`curl`、`ca-certificates`（支持 `TZ` 时区变量） |
| 信号 | `STOPSIGNAL SIGTERM`，`CMD nginx -g daemon off;` |

镜像不再预建 `/opt/wms-static`、`/opt/ots-static` 之类静态目录，业务镜像按需自行 `mkdir` 或挂载卷。

## 文件

| 文件 | 说明 |
| --- | --- |
| `Dockerfile` | 镜像定义：基础镜像、COPY 配置、端口、启动命令 |
| `Dockerfile.official` | 基于官方 `ghcr.io/alibaba/tengine` 镜像的兼容版定义（手动构建） |
| `install.sh` | 编译安装脚本：configure 参数、debug/正式两遍编译、清理构建依赖（由 Dockerfile 的 RUN 调用） |
| `base-nginx.conf` | 主配置，构建时 COPY 到 `/etc/nginx/nginx.conf` |
| `base-proxy.conf` | 反代公共配置，COPY 到 `/etc/nginx/conf.d/` |
| `build.sh` | 本地构建 |
| `.github/workflows/build.yaml` | CI：源码编译，amd64 构建并推送到阿里云 |
| `.github/workflows/build-official.yaml` | CI：基于官方镜像手动构建并推送到阿里云 |

## 本地构建

```shell
./build.sh
# 指定 tengine 源码版本（支持 prerelease，如 3.2.0-rc6）
docker build --pull --no-cache --build-arg TENGINE_VERSION=3.2.0-rc6 -t tengine:latest .
```

## CI 构建

触发条件（workflow 为 `push.tags: '*'`）：

- **推 tag** 才会构建，推 branch **不会**触发
- 也可在 Actions → Tengine-Base → Run workflow 手动触发

### 发布新版本

```shell
git push origin main                   # 先推代码，不触发构建
git tag -a 3.2.0 -m "tengine 3.2.0"    # tag 名必须与上游 tengine 版本号一致
git push origin 3.2.0                  # 触发构建
```

产出 `tengine:3.2.0` 与 `tengine:latest`。

> 3.2.0 已于 2026-12-05 重新发布（修复 #2140，nginx 1.31.10）；推 `3.2.0` tag 会产出 `tengine:3.2.0` 并把 `tengine:latest` 指向它。

### 发布 prerelease

tag 同时作为镜像标签和 tengine 源码版本；`3.2.0-rc6` 不是最新正式 release，因此不覆盖 `latest`：

```shell
git tag -a 3.2.0-rc6 -m "tengine 3.2.0-rc6"
git push origin 3.2.0-rc6
```

产出 `tengine:3.2.0-rc6`（`tengine:latest` 保持不变）。

### 覆盖已有版本

改动需要重新产出同名镜像时，强制更新 tag（同样会触发一次新构建）：

```shell
git tag -f -a 3.2.0-rc6 -m "tengine 3.2.0-rc6" HEAD
git push -f origin 3.2.0-rc6
```

注意：

- 只有 tag 与上游最新正式 release 一致时才覆盖 `tengine:latest`，rc 等其余 tag 不会；业务侧引用建议固定版本号（如 `tengine:3.2.0`）
- 强制覆盖 tag 会改写远端 tag，其他人已经拉取的旧 tag 需要手动更新

## 基于官方镜像构建（可选）

官方已发布 `ghcr.io/alibaba/tengine:<tag>`，可基于它构建兼容版基础镜像，省去从源码编译。

> **3.2.0 已重新发布**（2026-12-05，修复 #2140，nginx core 1.31.10），官方 `3.2.0-alpine` 镜像也已刷新。
> 构建时源码固定到官方镜像对应的 commit `42db46458e57000ba51a2bb85e18b81a052cd092`（来自 GHCR provenance），`TENGINE_VERSION` 仍为 `3.2.0`，只用于镜像/配置标签。

- 推 tag：tag 名与官方镜像 tag 一致，如 `3.2.0-alpine`；源码 workflow 会跳过带 `-alpine` 的 tag
- 手动触发：Actions → **Tengine (official base)** → Run workflow，输入官方镜像 tag（默认 `3.2.0-alpine`，仅支持 `-alpine` 变体）
- 产出 `tengine:<官方tag>`（如 `tengine:3.2.0-alpine`），不覆盖 `tengine:latest`

```shell
git tag -a 3.2.0-alpine -m "tengine official base 3.2.0-alpine"
git push origin 3.2.0-alpine
```

本地等价构建（3.2.0 会自动使用固定 commit；其他版本按 tag 下载，也可用 `TENGINE_SOURCE_SHA` 指定 commit）：

```shell
docker build -f Dockerfile.official \
  --build-arg TENGINE_IMAGE=ghcr.io/alibaba/tengine:3.2.0-alpine \
  --build-arg TENGINE_VERSION=3.2.0 \
  -t tengine:3.2.0-alpine .
```

兼容性：

| 项 | 说明 |
| --- | --- |
| 保留 | `nginx` 命令（软链到 `tengine`）、`/etc/nginx` 配置路径、`nginx:nginx` 运行用户、stdout/stderr 日志、`envsubst`、`curl`、`headers-more 0.42`（动态编译并默认加载）、xslt / image_filter / geoip / stream_geoip 动态模块（按需 `load_module`） |
| 官方能力 | HTTP/3（xquic）、Tongsuo/NTLS、Lua 已内置，但兼容版配置未启用，需要时自行配置 |
| 不提供 | `nginx-debug` |
| 与源码版差异 | 默认配置替换为兼容版 `base-nginx.conf`，`SIGTERM` 停止，仅 amd64 |

官方配置路径仍可用：`/etc/tengine/tengine.conf` 软链到兼容版 `/etc/nginx/nginx.conf`。

镜像带有启动保护：容器启动时会检查实际使用的配置（包括 `-c` 指定的），并自动修正：

- 缺少 headers-more 的 `load_module` 时补到文件开头
- 缺少 `user` 时补 `user nginx;`
- 缺少 `variables_hash_max_size` 时在 `http` 块补 `variables_hash_max_size 2048;`（官方二进制变量较多，默认 1024 会告警）

因此业务镜像把配置覆盖成原始 `base-nginx.conf` 时也能正常启动。若配置是只读挂载，脚本无法修改，需要在配置中手工加入上述两行；若业务镜像自定义了 `ENTRYPOINT`，则不会经过该保护，同样需要手工加载模块。

官方镜像的 Lua 运行时（`resty.core`、`cjson`）已软链到 LuaJIT 默认搜索路径，业务配置即使没有写 `lua_package_path` / `lua_package_cpath` 也能直接 `require`。

部分运行环境会在 seccomp 层拦截 `pwrite64`，表现为 `pwrite() ".../nginx.pid" failed (1: Operation not permitted)`。镜像内置了 pwrite shim，启动 `nginx`/`tengine` 时通过 `LD_PRELOAD` 把 `pwrite`/`pwritev` 改为 `lseek`+`write`。更推荐同时在容器安全策略中允许 `pwrite64`；若业务镜像自定义了 `ENTRYPOINT`，需要自行设置 `LD_PRELOAD=/usr/local/lib/libpwrite_shim.so` 或放开该 syscall。

`base-nginx.conf` 不再覆盖 `pid`：源码编译镜像使用编译默认的 `/var/run/nginx.pid`，官方镜像使用原始默认的 `/run/tengine.pid`。

官方镜像的临时目录（`/var/cache/tengine`、`/var/cache/nginx`）在构建时统一为 `nginx` 属主并预建五个 `*_temp` 子目录；启动时若以 root 运行，entrypoint 还会按配置里的 `user` 再对齐一次属主，避免官方镜像里 tengine/nginx 混用导致 `proxy_temp` 写入报 Permission denied。业务镜像若自定义 `ENTRYPOINT`，需要保证临时目录属主与 worker 用户一致。

需要配置仓库 Variables / Secrets：

| 名称 | 类型 | 说明 |
| --- | --- | --- |
| `ALIYUN_REGISTRY` | Variables | 例如 `registry.cn-hangzhou.aliyuncs.com` |
| `ALIYUN_NAME_SPACE` | Variables | 镜像命名空间 |
| `ALIYUN_REGISTRY_USER` | Secrets | 仓库用户名 |
| `ALIYUN_REGISTRY_PASSWORD` | Secrets | 仓库密码 |

推送结果：`tengine:<tag>`（如 `tengine:3.2.0`），tag 与上游最新正式 release 一致时额外推送 `tengine:latest`。
