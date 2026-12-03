# syntax=docker/dockerfile:1

# ---------- 阶段 1：编译前端（用 Node 镜像） ----------
FROM node:22-alpine AS fe-build
WORKDIR /src/frontend

# 先只复制依赖清单，这样改动源码时能复用 Docker 缓存
COPY frontend/package.json frontend/package-lock.json ./
RUN npm ci

# 再复制前端源码并打包
COPY frontend/ ./
RUN npm run build:direct

# ---------- 阶段 2：编译后端（用 Go 镜像） ----------
FROM golang:1.24-alpine AS be-build
WORKDIR /src/backend

COPY backend/go.mod backend/go.sum ./

# 关键：配置国内 Go 模块代理，解决容器内访问 proxy.golang.org 被拒的问题
# goproxy.cn（七牛）比较稳定，direct 表示代理不可用时回退到直连源码仓库
ENV GOPROXY=https://goproxy.cn,direct
# 跳过远程校验数据库：go.sum 已经提供完整性校验，避免 sum.golang.org 连不上
ENV GOSUMDB=off

RUN go mod download

COPY backend/ ./
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -o /out/guide ./cmd/guide

# ---------- 阶段 3：运行时（最精简的镜像） ----------
FROM alpine:3.20
# ca-certificates 用于 HTTPS（调 AI/模型接口需要）；tzdata 用于时区
RUN apk add --no-cache ca-certificates tzdata

WORKDIR /app

# 关键：后端会去“二进制上一级目录”找 frontend/dist，
# 所以二进制放 /app/bin/guide，前端放 /app/frontend/dist 才能对上
COPY --from=be-build /out/guide /app/bin/guide
COPY --from=fe-build /src/frontend/dist /app/frontend/dist

# 默认监听 127.0.0.1 在容器里外部访问不到，必须改成 0.0.0.0
ENV GUIDE_ADDR=0.0.0.0:8082
ENV TZ=Asia/Shanghai

EXPOSE 8082
CMD ["/app/bin/guide"]
