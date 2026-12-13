#!/bin/bash
set -euo pipefail

cd ~/autodeploy/casdoor/ || exit 1

IMAGE_ARG=""
IMAGE_NAME="${IMAGE_NAME:-}"
ALIYUN_ACR_USERNAME="${ALIYUN_ACR_USERNAME:-}"
ALIYUN_ACR_PASSWORD="${ALIYUN_ACR_PASSWORD:-}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        -i|--image)
            IMAGE_ARG="${2:-}"
            if [ -z "$IMAGE_ARG" ]; then
                echo "错误: $1 缺少参数值" >&2
                exit 1
            fi
            shift 2
            ;;
        -h|--help)
            echo "用法: $0 [-i <image_name>] [image_name]"
            exit 0
            ;;
        *)
            if [ -z "$IMAGE_ARG" ]; then
                IMAGE_ARG="$1"
            fi
            shift
            ;;
    esac
done

TARGET_ENV_FILE=".env"

if [ -n "$IMAGE_ARG" ]; then
    IMAGE_NAME="$IMAGE_ARG"
fi

if [ -z "$IMAGE_NAME" ] && [ -f "$TARGET_ENV_FILE" ]; then
    IMAGE_NAME=$(grep "^IMAGE_NAME=" "$TARGET_ENV_FILE" | head -n 1 | cut -d'=' -f2- | tr -d '"' | tr -d "'" || true)
fi

echo "开始部署 casdoor..."
echo "检测到的镜像名称: $IMAGE_NAME"

if [ -z "$IMAGE_NAME" ]; then
    echo "错误: 无法确定镜像名称。请通过参数指定、设置环境变量或在 $TARGET_ENV_FILE 中定义 IMAGE_NAME"
    exit 1
fi

upsert_env() {
    touch "$TARGET_ENV_FILE"
    if grep -q "^$1=" "$TARGET_ENV_FILE"; then
        sed -i "s|^$1=.*|$1=$2|" "$TARGET_ENV_FILE"
    else
        if [ -s "$TARGET_ENV_FILE" ] && [ "$(tail -c1 "$TARGET_ENV_FILE")" != "" ]; then
            echo >> "$TARGET_ENV_FILE"
        fi
        echo "$1=$2" >> "$TARGET_ENV_FILE"
    fi
}

upsert_env IMAGE_NAME "$IMAGE_NAME"
export IMAGE_NAME="$IMAGE_NAME"

mkdir -p logs

if [ -n "$ALIYUN_ACR_USERNAME" ] && [ -n "$ALIYUN_ACR_PASSWORD" ]; then
    echo "登录阿里云镜像仓库..."
    docker login --username="$ALIYUN_ACR_USERNAME" --password="$ALIYUN_ACR_PASSWORD" registry.cn-hangzhou.aliyuncs.com
fi

COMPOSE_ARGS=(-p casdoor --env-file "$TARGET_ENV_FILE" -f docker-compose.yml)
if [ -f "docker-compose.override.yml" ]; then
    COMPOSE_ARGS+=(-f docker-compose.override.yml)
fi
if [ -f "docker-compose.local.yml" ]; then
    echo "检测到本地覆盖配置: docker-compose.local.yml"
    COMPOSE_ARGS+=(-f docker-compose.local.yml)
fi

if [[ "$IMAGE_NAME" == *"/"* ]]; then
    echo "拉取远程镜像 $IMAGE_NAME..."
    docker compose "${COMPOSE_ARGS[@]}" pull || echo "警告: 远程镜像拉取失败，尝试使用本地已有镜像"
fi

docker compose "${COMPOSE_ARGS[@]}" down
docker compose "${COMPOSE_ARGS[@]}" up -d

echo "部署完成！"
