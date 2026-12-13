# 个人主页 Docker 部署实践

一个纯 HTML 的个人简介页，练习从「写页面」到「单容器部署」再到「Compose 双容器反向代理」的完整流程。

## 目录结构

```
.
├── index.html              # 个人简介页
├── Dockerfile              # 页面镜像的构建文件
├── .dockerignore           # 构建上下文里排除无关文件
├── compose.yaml            # 两个服务：web + proxy
├── proxy/
│   └── default.conf        # 反向代理的 nginx 配置
├── screenshot.png          # 访问效果截图
└── README.md
```

## 关于端口的一个说明

作业里写的是访问 `http://localhost:123456`。但 **TCP 端口号的范围是 1–65535**，`123456` 超出上限，Docker 会直接拒绝：

```text
$ docker run --rm -p 123456:80 profile-web:1.0
docker: invalid hostPort: 123456
```

浏览器同样访问不到这个端口。因此本项目统一使用等价的 **12345** 端口，访问地址为 `http://localhost:12345`。除此之外，实现方式和作业要求完全一致。

## 运行方式

### 方式一：单容器（对应任务三）

```bash
# 构建镜像
docker build -t profile-web:1.0 .

# 运行容器
docker run -d --name profile-web -p 12345:80 profile-web:1.0

# 浏览器打开
# http://localhost:12345
```

停止并删除：

```bash
docker rm -f profile-web
```

### 方式二：Compose 双容器（对应任务五）

```bash
docker compose up -d --build    # 构建并启动 web + proxy
docker compose ps               # 查看两个容器状态
docker compose logs -f proxy    # 看代理日志
docker compose down             # 停止并清理
```

然后浏览器访问 `http://localhost:12345`，请求会先到 proxy，再由 proxy 转发给 web。

---

## 任务三：Dockerfile 与单容器

### 1. Dockerfile 里需要哪些指令，每一行分别做什么

```dockerfile
FROM nginx:1.27-alpine                                  # 基础镜像
ENV APP_ENV="homework"                                  # 容器内环境变量
COPY index.html /usr/share/nginx/html/index.html         # 把页面复制进镜像
EXPOSE 80                                                # 声明容器内监听 80
CMD ["nginx", "-g", "daemon off;"]                        # 启动命令
```

| 指令 | 作用 |
|---|---|
| `FROM` | 指定基础镜像。新镜像从 `nginx:1.27-alpine` 出发，已经自带 nginx 程序、默认配置和静态目录，不必自己装 nginx。 |
| `ENV` | 在镜像里写入环境变量，容器运行时就能读到，也可用 `-e` 覆盖。 |
| `COPY` | 把构建上下文（`docker build .` 的那个目录）里的文件复制到镜像的文件系统中，这里把页面放到 nginx 的默认站点根目录。 |
| `EXPOSE` | 声明「这个镜像里的程序会监听 80 端口」。它只是元数据和文档，不会真的把端口发不发布出去。 |
| `CMD` | 容器启动时执行的命令，`daemon off;` 让 nginx 在前台运行，否则主进程退出容器就结束了。 |

`RUN` 在这里不需要，因为没有要安装的软件；`WORKDIR`、`ENTRYPOINT`、`ARG` 也不是必需的——最小可用版本就是上面这几行。

### 2. 为什么选 nginx？页面放哪个目录？

因为这是一个纯静态 HTML，nginx 正是为静态文件服务而生的：镜像体积小、默认配置就能直接托管目录、性能足够、官方镜像维护活跃，作为「只放一个页面的 Web 服务器」几乎是零成本的选择。换成 `httpd`、`caddy` 也能做到，但 nginx 的官方文档和默认目录最容易查到。

页面要放到 nginx 镜像的默认站点根目录：**`/usr/share/nginx/html/`**，首页文件名必须是 `index.html`。默认配置里 `root /usr/share/nginx/html;` 加 `index index.html;`，所以文件放进去就能直接访问。

### 3. `EXPOSE` 和 `-p` 端口映射的区别

两者完全不是一回事：

- **`EXPOSE 80`**：写在镜像里，只表示「容器内进程监听 80」，属于声明/文档。它不会让宿主机或外网访问到这个端口，容器之间也不靠它通信。
- **`-p 12345:80`**：写在 `docker run`（或 compose 的 `ports`）里，是运行时的真实动作——Docker 在宿主机上监听 12345，把流量转发到该容器网络的 80 端口。

所以：不写 `EXPOSE` 也能用 `-p` 映射（照常工作）；只写 `EXPOSE` 不写 `-p`，宿主机根本连不上。`EXPOSE` 的价值在于让别人（和工具）知道这个镜像「应该」映射哪个端口。

### 4. 改了页面为什么必须重新构建？只重启行不行？

不行。`COPY index.html` 发生在**构建阶段**，页面文件被「烤」进了镜像层，容器运行时用的是镜像里那份副本，和宿主机上的 `index.html` 已经没有关系了。

- 只 `docker restart`：容器的文件系统不变，看到的还是旧页面。
- 修改宿主机文件后必须 `docker build` 出新镜像，再删掉旧容器、用新镜像重新 `docker run`（`docker run` 每次都会基于当前镜像创建新容器）。

如果希望改页面不用重建，可以把目录挂载进去（开发时的常见做法）：

```bash
docker run -d -p 12345:80 -v "%cd%/index.html:/usr/share/nginx/html/index.html:ro" profile-web:1.0
```

这是「运行时覆盖」，属于开发调试手段；作业要求的是把文件打进镜像，所以正式版本仍然重新构建。

### 5. `ENV` 是什么？怎么指定？什么情况下需要？

`ENV` 在镜像里设置环境变量，构建时和容器运行时都能读取。有两种写法：

```dockerfile
ENV APP_ENV=homework            # 旧式，空格后的内容整体作为值
ENV APP_ENV="homework" APP_MODE="demo"   # 一次设多个
```

运行时可覆盖：`docker run -e APP_ENV=prod ...`，或 compose 里的 `environment:` / `env_file:`。

需要环境变量的典型场景是**同一份镜像要在不同环境跑出不同行为**，比如数据库地址、API 密钥、日志级别、时区、开关特性。硬编码进镜像会导致「测试镜像」和「生产镜像」不是同一份，失去「一次构建、多处运行」的意义。

本项目的页面是纯静态的，没有真正需要配置的东西，`APP_ENV` 只是演示用法。

---

## 任务四：镜像仓库、命名空间与版本

**选择：Docker Hub 官方 `library/nginx`，固定版本 `nginx:1.27-alpine`。**

理由：

1. **仓库**：Docker Hub 是 nginx 官方镜像的发布地，`docker pull nginx` 默认就指向这里，镜像签名、更新记录、CVE 修复都最透明。
2. **命名空间**：用官方 `library/nginx`（即 `nginx`），而不是 `bitnami/nginx` 这类第三方。官方镜像由 nginx 团队维护，配置路径、默认文件、行为与官方文档完全一致，出问题时网上能搜到的答案都对得上。
3. **版本**：固定 `1.27-alpine`，不写 `latest`。

### `nginx:1.27-alpine` 与 `nginx:latest` 的区别

- `latest` 是一个**会变的标签**，指向当前最新的稳定版。今天拉到的可能是 1.29，下个月重建就变成 1.30，镜像内容、默认配置、甚至依赖库都可能变。别人复现你的项目时拿到的不一定是你验证过的版本。
- `1.27-alpine` 把**主次版本写死**，拉到的永远是 1.27.x 的 alpine 版本，构建结果可复现。将来升级是显式动作，可以自己控制节奏。

对于要交付、要被别人复现的项目，固定版本是基本要求。

### `alpine`、`slim`、`bookworm` 这些后缀是什么意思

它们标的是**基础操作系统层**，也就是镜像里那套用户空间来自哪个发行版：

| 后缀 | 含义 | 体积/特点 |
|---|---|---|
| `alpine` | 基于 Alpine Linux（musl libc + busybox） | 最小，约 20 MB 级；缺一些 glibc 生态兼容性 |
| `slim` | 基于 Debian，但删掉了文档、编译器、Python 等非运行必需包 | 中等，Debian 的 glibc 兼容性好 |
| `bookworm` / `bullseye` | Debian 的发行版代号（12 / 11），完整版 | 较大，工具最全 |
| 无后缀 | 通常是完整版默认发行版 | 最大 |

对纯静态页面托管来说，镜像里跑的是编译好的 nginx 二进制，不需要 glibc 兼容性，也不需要额外工具，`alpine` 是最省空间的正确选择（本项目镜像约 50 MB，而完整 Debian 版本约 190 MB）。

### `library/nginx` 和 `bitnami/nginx` 有什么区别

区别在**谁维护、按什么约定打包**：

- `library/nginx`（官方）：由 nginx 官方团队维护，和 nginx.org 的文档、默认配置一一对应，是「原版」。
- `bitnami/nginx`：由 Bitnami（现属 VMware/Broadcom）维护的第三方加固镜像，特点是近零漏洞、非 root 运行、目录结构和配置路径按它们自己的规范（如 `/opt/bitnami/nginx`），并且会定期跟随上游安全更新。

选哪个取决于需求：学习、对齐官方文档、路径可预测 → 官方；生产环境对安全基线有硬要求（非 root、CVE 少）→ 可以用 Bitnami，但要接受配置路径不同、文档不能直接照抄。

---

## 任务五：Compose 起两个容器

### 1. docker-compose 是什么？比手动起单容器好在哪

Compose 是 Docker 官方的**多容器编排工具**，用一份 YAML 描述「这个应用由哪些容器组成、怎么构建、怎么连」，然后用一条命令统一创建、启停、销毁。

相比手敲一串 `docker run`，好处是：

- **声明式**：整套拓扑写在文件里，进 Git，可审阅、可复现，换台机器 `docker compose up` 就跑起来。
- **自动组网**：Compose 会建一个专用网络，把服务都放进去，服务之间直接用服务名互访，不用记 IP。
- **统一生命周期**：一条命令拉起全部，`down` 时按依赖顺序清理，不用手动记住一堆容器名。
- **启动顺序与依赖**：`depends_on` 表达服务之间的先后关系。
- **配置集中**：端口、挂载、环境变量、重启策略都在一处，改环境不用改命令历史。

### 2. 两个服务怎么定义，谁需要发布端口

```yaml
services:
  web:                       # 页面服务，自己构建镜像
    build: .
    image: profile-web:1.0
    expose:
      - "80"

  proxy:                     # 代理服务，用现成 nginx 镜像
    image: nginx:1.27-alpine
    ports:
      - "12345:80"
    volumes:
      - ./proxy/default.conf:/etc/nginx/conf.d/default.conf:ro
    depends_on:
      - web
```

只有 **proxy 需要发布端口**（`ports: 12345:80`），它是唯一对外暴露的入口。web 只用 `expose` 在内部声明 80，不映射到宿主机。

### 3. proxy 怎么用服务名访问 web？为什么 web 不用发布端口

因为 Docker 内置了一个**内嵌 DNS**。在同一个用户自定义网络里，每个容器的**服务名**会被注册成一条 DNS 记录，指向该容器的 IP。所以代理配置里直接写：

```nginx
proxy_pass http://web:80;
```

nginx 启动后解析 `web` 得到 web 容器的 IP，把请求转发过去。

web 不需要发布端口，是因为**端口映射只服务于「从宿主机外侧进来」的流量**。proxy 和 web 在同一个网络里，走的是容器之间的直接通信，web 的 80 端口本来就对同网络内的容器开放。把 web 也映射出去只会多一个绕过代理的入口，既没必要也不安全。

### 4. 两个容器默认在什么网络里？服务名怎么解析成 IP

不显式写 `networks` 时，Compose 会为这个项目创建一个名为 `<项目名>_default` 的 **bridge 网络**（项目名默认取目录名），并把所有服务都接进去。本项目就是 `new-chat_default` 这类名字。

解析过程：

1. 容器内的 `/etc/resolv.conf` 指向 Docker 的 DNS 服务器 `127.0.0.11`；
2. 容器里发起对 `web` 的解析请求，`127.0.0.11` 查内置的服务名/别名表；
3. 命中返回 `web` 容器在当前网络里的 IP；
4. 结果按 DNS 的 TTL 缓存，容器重建后 IP 变化也能通过重新解析跟上。

注意：默认的 `bridge` 网络**不支持**服务名解析，必须是用户自定义网络（Compose 自动建的就是自定义网络），这也是「为什么 compose 里写服务名能通、手动 `docker run --link` 才麻烦」的原因。

### 5. `depends_on` 能保证 web 已经准备好接收请求吗？

**不能。** `depends_on` 只保证**启动顺序**：先创建并启动 web 容器，再启动 proxy 容器。它默认不检查 web 里的 nginx 是否已经起来、端口是否已经在监听。

后果是：proxy 可能比 web 先就绪，此刻访问会拿到 `502 Bad Gateway`。

几种缓解方式：

- `depends_on` 配合 `condition: service_healthy`，再给 web 加 `healthcheck`——这才是「等到真的能服务」的写法：

  ```yaml
  web:
    healthcheck:
      test: ["CMD", "wget", "-qO-", "http://localhost/"]
      interval: 3s
      retries: 10
  proxy:
    depends_on:
      web:
        condition: service_healthy
  ```

- 让应用层自己重试（proxy 只是转发，nginx 会把失败返回给用户，所以要靠 `proxy_next_upstream` 或上游重试）；
- 业务上能容忍：nginx 解析上游失败只会报错，刷新一下即可。

本项目保持作业要求的简版 `depends_on`，但已知它不保证就绪；生产环境应改用 healthcheck 版本。

---

## 验证记录

单容器（任务三）：

```text
$ docker build -t profile-web:1.0 .
$ docker run -d --name profile-web -p 12345:80 profile-web:1.0
$ docker ps
profile-web   profile-web:1.0   0.0.0.0:12345->80/tcp   Up
$ curl -I http://localhost:12345
HTTP/1.1 200 OK
Server: nginx/1.27.5
```

Compose 双容器（任务五）：

```text
$ docker compose up -d --build
 Network new-chat_default  Created
 Container profile-web      Started
 Container profile-proxy    Started

$ docker compose ps
NAME              IMAGE                STATUS
profile-proxy     nginx:1.27-alpine    Up
profile-web       profile-web:1.0      Up

$ docker ps --format "{{.Names}} -> {{.Ports}}"
profile-proxy -> 0.0.0.0:12345->80/tcp, [::]:12345->80/tcp
profile-web   -> 80/tcp                      # 只有内部端口，没有映射

$ docker network ls
new-chat_default   bridge                    # 两个容器都在这个网络里
$ docker inspect -f "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}" profile-web
172.18.0.2

$ curl -I http://localhost:12345
HTTP/1.1 200 OK
X-Served-By: profile-proxy                   # 证明请求确实经过了 proxy
```

访问效果见 `screenshot.png`（页面本身）。如果需要在截图里带上地址栏，打开 `http://localhost:12345` 后按 `Win + Shift + S` 自己截一张即可。

---

## 附：关于镜像拉取

国内网络直连 Docker Hub 经常超时（`registry-1.docker.io ... no HTTPS proxy`）。本机就是通过镜像站拉取后重打标签解决的，Dockerfile 里仍然写官方的 `nginx:1.27-alpine`：

```bash
docker pull docker.xuanyuan.me/library/nginx:1.27-alpine
docker tag  docker.xuanyuan.me/library/nginx:1.27-alpine nginx:1.27-alpine
```

也可以给 Docker Desktop 配 `registry-mirrors`（Settings → Docker Engine），之后 `docker pull nginx` 会自动走镜像站。

## 附：Git 提交

本仓库已在本地完成多次提交，每次对应一件独立的事，按时间顺序大致是：

| 提交信息 | 内容 |
|---|---|
| `feat: 添加个人简介页 index.html` | 页面本身 |
| `build: 添加 Dockerfile，用 nginx:1.27-alpine 托管静态页面` | 镜像构建 + `.dockerignore` |
| `feat: 用 compose 编排 web 与 proxy，proxy 反向代理到 web:80` | 两个服务 + 代理配置 |
| `docs: 补充 README，记录部署方式与任务三、四、五的解答` | 文档与截图 |

具体的提交号和数量用 `git log --oneline` 查看（文档的后续修订会再产生几次提交）。

还差「推到 GitHub」这一步，需要你自己的账号：

```bash
# 1) 在 GitHub 网页上新建一个 Public 仓库，不要勾选初始化 README
# 2) 关联远程并推送
git remote add origin https://github.com/<你的用户名>/<仓库名>.git
git push -u origin main
```

推送时如果要求登录，用 GitHub 的 Personal Access Token 当密码（Settings → Developer settings → Personal access tokens），而不是账号密码。

后续想继续提交：

```bash
git add -A
git commit -m "fix: 修改页面文案"
git push
```