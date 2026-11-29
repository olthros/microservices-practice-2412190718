#!/usr/bin/env bash
# week-10 配置管理：把 config/nacos/*.yaml 发布到 Nacos 配置中心（幂等）
# 用法: bash scripts/config-init.sh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ -f .env ]]; then
    set -a
    # shellcheck disable=SC1091
    source .env
    set +a
fi

NACOS_URL="${NACOS_URL:-http://localhost:8848}"
NACOS_USERNAME="${NACOS_USERNAME:-nacos}"
CONFIG_GROUP="${CONFIG_GROUP:-PERSONAL_GROUP}"
NACOS_PASSWORD="${NACOS_PASSWORD:-}"

fail() {
    echo "[FAIL] $*" >&2
    exit 1
}

command -v curl >/dev/null 2>&1 || fail "未找到 curl，请先安装 curl"
[[ -n "$NACOS_PASSWORD" ]] ||
    fail "NACOS_PASSWORD 未设置：请先在 .env 中配置 Nacos 控制台密码"

echo "=================================================="
echo " Nacos 配置初始化"
echo " Nacos:  $NACOS_URL"
echo " Group:  $CONFIG_GROUP"
echo "=================================================="

echo
echo "=== 1. 登录 Nacos 获取 accessToken ==="
LOGIN_BODY="$(curl -sS --max-time 10 \
    -X POST "$NACOS_URL/nacos/v3/auth/user/login" \
    -d "username=$NACOS_USERNAME" \
    --data-urlencode "password=$NACOS_PASSWORD")"
ACCESS_TOKEN="$(printf '%s' "$LOGIN_BODY" |
    sed -n 's/.*"accessToken":"\([^"]*\)".*/\1/p')"

if [[ -z "$ACCESS_TOKEN" ]]; then
    fail "Nacos 登录失败：$LOGIN_BODY"
fi
echo "[OK] 登录成功"

echo
echo "=== 2. 发布配置（Data ID 见 config/nacos/） ==="
shopt -s nullglob
FILES=(config/nacos/*.yaml)
[[ ${#FILES[@]} -gt 0 ]] || fail "config/nacos 目录下没有 yaml 配置文件"

for FILE in "${FILES[@]}"; do
    DATA_ID="$(basename "$FILE")"

    HTTP_CODE="$(curl -sS -o /tmp/nacos-config-init.out -w '%{http_code}' \
        --max-time 10 \
        -X POST "$NACOS_URL/nacos/v3/admin/cs/config?accessToken=$ACCESS_TOKEN" \
        --data-urlencode "dataId=$DATA_ID" \
        --data-urlencode "groupName=$CONFIG_GROUP" \
        --data-urlencode "type=yaml" \
        --data-urlencode "content@$FILE")"

    if [[ "$HTTP_CODE" == "200" ]] &&
        grep -q '"code":0' /tmp/nacos-config-init.out; then
        echo "[OK]   $DATA_ID"
    else
        echo "[FAIL] $DATA_ID -> HTTP $HTTP_CODE $(cat /tmp/nacos-config-init.out)"
        exit 1
    fi
done

echo
echo "=== 3. 当前 group=$CONFIG_GROUP 下的配置列表 ==="
curl -sS --max-time 10 \
    "$NACOS_URL/nacos/v3/admin/cs/config/list?accessToken=$ACCESS_TOKEN&groupName=$CONFIG_GROUP&pageNo=1&pageSize=50" |
    grep -o '"dataId":"[^"]*"' |
    sed 's/"dataId":"/ - /; s/"$//'

echo
echo "配置初始化完成。服务启动命令："
echo "  docker compose up -d --build"
echo "验收命令："
echo "  bash scripts/config-test.sh"
