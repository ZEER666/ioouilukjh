# 1) 基础镜像：官方 Docker Hub 的 nginx，固定到 1.27 系列的 alpine 变体
FROM nginx:1.27-alpine

# 2) 容器内环境变量，可在运行时用 -e / --env 覆盖
ENV APP_ENV="homework"

# 3) 把宿主机当前目录的 index.html 复制到镜像里的 nginx 站点根目录
COPY index.html /usr/share/nginx/html/index.html

# 4) 声明容器内监听的端口（仅起文档作用，不真正放开端口）
EXPOSE 80

# 5) 容器启动时前台运行 nginx，保证容器不退出
CMD ["nginx", "-g", "daemon off;"]