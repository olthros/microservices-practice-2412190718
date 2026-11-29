#!/usr/bin/env bash
# week-10 配置管理验收脚本
# 证明：
#   1) 配置中心接入：4 个服务都从 Nacos 读取配置（marker 只存在于 Nacos）
#   2) 多环境配置：dev / test 两套 Data ID，通过 APP_CONFIG_ENV 切换
#   3) 动态配置验证：修改 Nacos 配置后服务无需重启即生效（JWT 有效期、预约开关）
#   4) 安全配置：.env 不入库、.env.example 无真实密钥、Nacos 配置无非敏感信息外泄
# 用法: bash scripts/config-test.sh
set -uo pipefail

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
GATEWAY_URL="${GATEWAY_URL:-http://localhost:8080}"
USER_URL="${USER_URL:-http://localhost:8081}"
BOOKING_URL="${BOOKING_URL:-http://localhost:8083}"
NACOS_PASSWORD="${NACOS_PASSWORD:-}"

PASS=0
FAIL=0
TOKEN=""
USER_SERVICE_TEST_ENV=0

pass() {
    PASS=$((PASS + 1))
    echo "[PASS] $1"
}

fail() {
    FAIL=$((FAIL + 1))
    echo "[FAIL] $1"
}

# 从 JSON 中取字段值：先按字符串解析，再按数字/布尔解析
json_value() {
    local json="$1"
    local field="$2"
    local quoted
    quoted="$(printf '%s' "$json" |
        sed -n 's/.*"'"$field"'":"\([^"]*\)".*/\1/p')"
    if [[ -n "$quoted" ]]; then
        printf '%s' "$quoted"
        return 0
    fi
    printf '%s' "$json" |
        sed -n 's/.*"'"$field"'":\([^,}]*\).*/\1/p'
}

http_get_body() {
    curl -sS --max-time 5 "$1" 2>/dev/null || true
}

# 轮询等待 /api/config 中某字段变为期望值
wait_value() {
    local label="$1"
    local url="$2"
    local field="$3"
    local expected="$4"
    local timeout="${5:-90}"
    local body=""
    local value=""
    local i

    for ((i = 1; i <= timeout; i++)); do
        body="$(http_get_body "$url/api/config")"
        value="$(json_value "$body" "$field")"
        if [[ "$value" == "$expected" ]]; then
            echo "  [OK] $label $field=$value（等待 ${i}s）"
            return 0
        fi
        sleep 1
    done

    echo "  [FAIL] $label $field 期望 '$expected'，实际 '${value:-<空>}'"
    echo "         响应：${body:-<无响应>}"
    return 1
}

nacos_login() {
    local body
    body="$(curl -sS --max-time 10 \
        -X POST "$NACOS_URL/nacos/v3/auth/user/login" \
        -d "username=$NACOS_USERNAME" \
        --data-urlencode "password=$NACOS_PASSWORD" 2>/dev/null || true)"
    printf '%s' "$body" |
        sed -n 's/.*"accessToken":"\([^"]*\)".*/\1/p'
}

nacos_publish_file() {
    local file="$1"
    local http
    http="$(curl -sS -o /tmp/nacos-publish.out -w '%{http_code}' \
        --max-time 10 \
        -X POST "$NACOS_URL/nacos/v3/admin/cs/config?accessToken=$TOKEN" \
        --data-urlencode "dataId=$(basename "$file")" \
        --data-urlencode "groupName=$CONFIG_GROUP" \
        --data-urlencode "type=yaml" \
        --data-urlencode "content@$file" 2>/dev/null || true)"
    [[ "$http" == "200" ]] && grep -q '"code":0' /tmp/nacos-publish.out
}

nacos_publish_text() {
    local data_id="$1"
    local text="$2"
    local tmp
    local http
    tmp="$(mktemp /tmp/nacos-config-XXXXXX.yaml)"
    printf '%s\n' "$text" >"$tmp"
    http="$(curl -sS -o /tmp/nacos-publish.out -w '%{http_code}' \
        --max-time 10 \
        -X POST "$NACOS_URL/nacos/v3/admin/cs/config?accessToken=$TOKEN" \
        --data-urlencode "dataId=$data_id" \
        --data-urlencode "groupName=$CONFIG_GROUP" \
        --data-urlencode "type=yaml" \
        --data-urlencode "content@$tmp" 2>/dev/null || true)"
    rm -f "$tmp"
    [[ "$http" == "200" ]] && grep -q '"code":0' /tmp/nacos-publish.out
}

publish_baseline_configs() {
    local file
    for file in config/nacos/*.yaml; do
        [[ -e "$file" ]] || continue
        if nacos_publish_file "$file"; then
            echo "  [OK]   $(basename "$file")"
        else
            echo "  [WARN] $(basename "$file") 发布失败"
        fi
    done
}

# 登录并取 JWT 有效期（expiresIn 秒）。
# 服务刚重启时网关负载均衡缓存可能短暂过期，失败时重试，并用直连 user-service 兜底。
login_expires_in() {
    local body expires i
    for ((i = 1; i <= 20; i++)); do
        body="$(curl -sS --max-time 10 \
            -X POST "$GATEWAY_URL/api/auth/login" \
            -H 'Content-Type: application/json' \
            -d '{"username":"member","password":"root"}' 2>/dev/null || true)"
        expires="$(json_value "$body" "expiresIn")"
        if [[ -n "$expires" ]]; then
            printf '%s' "$expires"
            return 0
        fi

        body="$(curl -sS --max-time 10 \
            -X POST "$USER_URL/api/auth/login" \
            -H 'Content-Type: application/json' \
            -d '{"username":"member","password":"root"}' 2>/dev/null || true)"
        expires="$(json_value "$body" "expiresIn")"
        if [[ -n "$expires" ]]; then
            printf '%s' "$expires"
            return 0
        fi

        sleep 2
    done

    printf ''
    return 1
}

# 退出时恢复基线配置与 dev 环境，避免弄脏环境
restore_environment() {
    local rc=$?
    trap - EXIT

    if [[ "$USER_SERVICE_TEST_ENV" == "1" ]]; then
        echo
        echo "=== 恢复 user-service 为 dev 环境 ==="
        docker compose up -d --no-deps user-service >/dev/null 2>&1 || true
        wait_value "user-service(dev)" "$USER_URL" "app.env" "dev" 120 || true
    fi

    if [[ -n "$TOKEN" && -d config/nacos ]]; then
        echo
        echo "=== 恢复 config/nacos 基线配置 ==="
        publish_baseline_configs
    fi

    exit "$rc"
}
trap restore_environment EXIT

echo "=================================================="
echo " week-10 Nacos 配置中心验收"
echo " Nacos: $NACOS_URL   Group: $CONFIG_GROUP"
echo "=================================================="

echo
echo "=== 0. 前置检查 ==="
command -v curl >/dev/null 2>&1 || {
    echo "[FAIL] 未找到 curl"
    exit 1
}
[[ -f .env ]] || echo "  [WARN] 未找到 .env，使用当前 shell 环境变量"
[[ -n "$NACOS_PASSWORD" ]] || {
    echo "[FAIL] NACOS_PASSWORD 未设置：请先在 .env 中配置 Nacos 密码"
    exit 1
}

TOKEN="$(nacos_login)"
if [[ -z "$TOKEN" ]]; then
    echo "[FAIL] Nacos 登录失败：请确认 Nacos 已启动、NACOS_PASSWORD 正确"
    exit 1
fi
echo "[OK] Nacos 登录成功"

COURSE_ADDRESS="$(docker compose port --index=1 course-service 8082 2>/dev/null |
    head -n 1 || true)"
COURSE_ADDRESS="${COURSE_ADDRESS/0.0.0.0/127.0.0.1}"
if [[ -z "$COURSE_ADDRESS" ]]; then
    echo "[FAIL] 未获取到 course-service 宿主机端口：请先执行 docker compose up -d --build"
    exit 1
fi
COURSE_URL="http://$COURSE_ADDRESS"
echo "[OK] course-service: $COURSE_URL"

echo
echo "=== 0.1 发布 config/nacos 基线配置到 Nacos ==="
publish_baseline_configs

echo
echo "=== 0.2 确认各服务已加载 Nacos 配置 ==="
ensure_config_loaded() {
    local name="$1"
    local url="$2"
    local container="$3"

    if wait_value "$name" "$url" "app.config.marker" "nacos-$name-dev" 20; then
        return 0
    fi

    echo "  -- $name 启动时未加载配置，重启服务后重试 --"
    docker compose restart "$container" >/dev/null 2>&1 || true
    wait_value "$name" "$url" "app.config.marker" "nacos-$name-dev" 150
}
for CHECK in "user-service|$USER_URL|user-service" \
    "course-service|$COURSE_URL|course-service" \
    "booking-service|$BOOKING_URL|booking-service" \
    "gateway-service|$GATEWAY_URL|gateway-service"; do
    CHECK_NAME="${CHECK%%|*}"
    CHECK_REST="${CHECK#*|}"
    CHECK_URL="${CHECK_REST%%|*}"
    CHECK_SERVICE="${CHECK_REST#*|}"
    if ensure_config_loaded "$CHECK_NAME" "$CHECK_URL" "$CHECK_SERVICE"; then
        pass "$CHECK_NAME 已加载 Nacos 配置"
    else
        fail "$CHECK_NAME 未能加载 Nacos 配置"
    fi
done

echo
echo "=== 1. 配置中心接入：多服务集中管理 ==="
check_service_config() {
    local name="$1"
    local url="$2"
    local body
    local app_env
    local marker
    local data_id

    body="$(http_get_body "$url/api/config")"
    app_env="$(json_value "$body" "app.env")"
    marker="$(json_value "$body" "app.config.marker")"
    data_id="$(json_value "$body" "dataId")"

    echo "  $name: dataId=$data_id group=$(json_value "$body" "group") app.env=$app_env marker=$marker"

    if [[ "$app_env" == "dev" && "$marker" == "nacos-$name-dev" ]]; then
        pass "$name 从 Nacos 读取 dev 配置（marker=$marker）"
    else
        fail "$name 未读取到 Nacos dev 配置（env=$app_env marker=$marker）"
    fi
}
check_service_config "user-service" "$USER_URL"
check_service_config "course-service" "$COURSE_URL"
check_service_config "booking-service" "$BOOKING_URL"
check_service_config "gateway-service" "$GATEWAY_URL"

for DATA_ID in user-service-dev.yaml course-service-dev.yaml \
    booking-service-dev.yaml gateway-service-dev.yaml; do
    CONTENT="$(curl -sS --max-time 5 \
        "$NACOS_URL/nacos/v3/admin/cs/config?accessToken=$TOKEN&dataId=$DATA_ID&groupName=$CONFIG_GROUP" 2>/dev/null || true)"
    if printf '%s' "$CONTENT" | grep -q "\"dataId\":\"$DATA_ID\""; then
        pass "Nacos 中存在 $DATA_ID（group=$CONFIG_GROUP）"
    else
        fail "Nacos 中未读到 $DATA_ID"
    fi
done

echo
echo "=== 2. 多环境配置：dev / test 两套 Data ID ==="
CONFIG_LIST="$(curl -sS --max-time 5 \
    "$NACOS_URL/nacos/v3/admin/cs/config/list?accessToken=$TOKEN&groupName=$CONFIG_GROUP&pageNo=1&pageSize=50" 2>/dev/null || true)"

for DATA_ID in user-service-dev.yaml user-service-test.yaml \
    course-service-dev.yaml course-service-test.yaml \
    booking-service-dev.yaml booking-service-test.yaml \
    gateway-service-dev.yaml gateway-service-test.yaml; do
    if printf '%s' "$CONFIG_LIST" | grep -q "\"dataId\":\"$DATA_ID\""; then
        pass "多环境配置存在：$DATA_ID"
    else
        fail "多环境配置缺失：$DATA_ID"
    fi
done

echo
echo "  -- 使用 APP_CONFIG_ENV=test 重启 user-service，验证环境切换 --"
if APP_CONFIG_ENV=test docker compose up -d --no-deps user-service >/dev/null 2>&1; then
    USER_SERVICE_TEST_ENV=1
    echo "  [OK] user-service 已按 test 环境重建，等待启动..."

    if wait_value "user-service(test)" "$USER_URL" "app.env" "test" 150; then
        if wait_value "user-service(test)" "$USER_URL" "app.config.marker" \
            "nacos-user-service-test" 60 &&
            wait_value "user-service(test)" "$USER_URL" "app.jwt.ttl-minutes" "30" 60; then
            pass "test 环境生效：app.env=test, marker=nacos-user-service-test, ttl-minutes=30"

            EXPIRES_IN="$(login_expires_in || true)"
            if [[ "$EXPIRES_IN" == "1800" ]]; then
                pass "test 环境 JWT 有效期 30 分钟（expiresIn=1800）"
            else
                fail "test 环境 expiresIn 期望 1800，实际 ${EXPIRES_IN:-<空>}"
            fi
        fi
    fi

    echo "  -- 恢复 user-service 为 dev 环境 --"
    if docker compose up -d --no-deps user-service >/dev/null 2>&1; then
        USER_SERVICE_TEST_ENV=0
        if wait_value "user-service(dev)" "$USER_URL" "app.env" "dev" 150; then
            pass "user-service 已恢复 dev 环境"
        fi
    else
        fail "恢复 user-service dev 环境失败"
    fi
else
    fail "按 test 环境重建 user-service 失败"
fi

echo
echo "=== 3. 动态配置验证：修改 Nacos 配置无需重启即生效 ==="
USER_DEV_BASELINE="$(cat config/nacos/user-service-dev.yaml)"
USER_TTL_90="${USER_DEV_BASELINE/ttl-minutes: 120/ttl-minutes: 90}"

echo "  -- 3.1 JWT 有效期动态调整（120 分钟 -> 90 分钟） --"
if nacos_publish_text "user-service-dev.yaml" "$USER_TTL_90"; then
    pass "已向 Nacos 发布 user-service-dev.yaml（ttl-minutes=90），未重启 user-service"
    if wait_value "user-service(动态)" "$USER_URL" "app.jwt.ttl-minutes" "90" 60; then
        pass "user-service 端点立即读到新配置 ttl-minutes=90"
    fi

    EXPIRES_IN="$(login_expires_in || true)"
    if [[ "$EXPIRES_IN" == "5400" ]]; then
        pass "新签发 JWT 有效期变为 90 分钟（expiresIn=5400，无需重新打包）"
    else
        fail "动态修改后 expiresIn 期望 5400，实际 ${EXPIRES_IN:-<空>}"
    fi

    nacos_publish_text "user-service-dev.yaml" "$USER_DEV_BASELINE" || true
    if wait_value "user-service(恢复)" "$USER_URL" "app.jwt.ttl-minutes" "120" 60; then
        pass "已恢复 ttl-minutes=120"
    fi
else
    fail "发布 user-service-dev.yaml 失败"
fi

echo
echo "  -- 3.2 预约业务开关动态关闭 / 开启 --"
if wait_value "booking-service" "$BOOKING_URL" "app.booking.enabled" "true" 60; then
    pass "预约开关基线为 true"
fi

MEMBER_BODY="$(curl -sS --max-time 10 \
    -X POST "$USER_URL/api/members" \
    -H 'Content-Type: application/json' \
    -d '{"name":"config-test-member","remainingSessions":5}')"
MEMBER_ID="$(json_value "$MEMBER_BODY" "id")"
COURSE_BODY="$(curl -sS --max-time 10 \
    -X POST "$COURSE_URL/api/courses" \
    -H 'Content-Type: application/json' \
    -d '{"name":"config-test-yoga","capacity":10,"bookedCount":0}')"
COURSE_ID="$(json_value "$COURSE_BODY" "id")"

if [[ -z "$MEMBER_ID" || -z "$COURSE_ID" ]]; then
    fail "创建测试会员/课程失败（memberId=$MEMBER_ID courseId=$COURSE_ID）"
else
    echo "  测试数据：memberId=$MEMBER_ID courseId=$COURSE_ID"

    BOOK_BODY="$(curl -sS --max-time 10 \
        -X POST "$BOOKING_URL/api/book?memberId=$MEMBER_ID&courseId=$COURSE_ID")"
    if [[ "$(json_value "$BOOK_BODY" "status")" == "SUCCESS" ]]; then
        pass "开关开启时预约成功（bookingId=$(json_value "$BOOK_BODY" "bookingId")）"
    else
        fail "开关开启时预约失败：$BOOK_BODY"
    fi

    COUNT_BEFORE="$(docker compose exec -T mysql-booking \
        mysql -uroot -proot -N booking_db \
        -e 'SELECT COUNT(*) FROM bookings' 2>/dev/null |
        tr -d '[:space:]')"

    BOOKING_DEV_BASELINE="$(cat config/nacos/booking-service-dev.yaml)"
    BOOKING_DISABLED="${BOOKING_DEV_BASELINE/enabled: true/enabled: false}"
    BOOKING_DISABLED="${BOOKING_DISABLED/预约功能已开启（Nacos 动态配置）/预约功能已关闭（Nacos 动态配置）}"

    if nacos_publish_text "booking-service-dev.yaml" "$BOOKING_DISABLED"; then
        pass "已向 Nacos 发布 booking-service-dev.yaml（app.booking.enabled=false），未重启 booking-service"
        if wait_value "booking-service(动态)" "$BOOKING_URL" \
            "app.booking.enabled" "false" 60; then
            pass "booking-service 端点立即读到 app.booking.enabled=false"
        fi

        RESPONSE="$(curl -sS --max-time 10 -w $'\n%{http_code}' \
            -X POST "$BOOKING_URL/api/book?memberId=$MEMBER_ID&courseId=$COURSE_ID")"
        HTTP_CODE="${RESPONSE##*$'\n'}"
        RESPONSE_BODY="${RESPONSE%$'\n'*}"

        if [[ "$HTTP_CODE" == "503" &&
            "$RESPONSE_BODY" == *"预约功能已关闭"* ]]; then
            pass "开关关闭后预约被拒绝（HTTP 503，提示来自 Nacos 配置）"
        else
            fail "开关关闭后预期 HTTP 503，实际 HTTP $HTTP_CODE $RESPONSE_BODY"
        fi

        COUNT_AFTER="$(docker compose exec -T mysql-booking \
            mysql -uroot -proot -N booking_db \
            -e 'SELECT COUNT(*) FROM bookings' 2>/dev/null |
            tr -d '[:space:]')"
        if [[ "$COUNT_AFTER" == "$COUNT_BEFORE" ]]; then
            pass "关闭期间失败请求未写入预约记录（bookings 行数仍为 $COUNT_AFTER）"
        else
            fail "关闭期间的失败请求写入了预约记录（$COUNT_BEFORE -> $COUNT_AFTER）"
        fi

        nacos_publish_text "booking-service-dev.yaml" "$BOOKING_DEV_BASELINE" || true
        if wait_value "booking-service(恢复)" "$BOOKING_URL" \
            "app.booking.enabled" "true" 60; then
            BOOK_BODY="$(curl -sS --max-time 10 \
                -X POST "$BOOKING_URL/api/book?memberId=$MEMBER_ID&courseId=$COURSE_ID")"
            if [[ "$(json_value "$BOOK_BODY" "status")" == "SUCCESS" ]]; then
                pass "恢复开关后预约再次成功（bookingId=$(json_value "$BOOK_BODY" "bookingId")，服务未重启）"
            else
                fail "恢复开关后预约失败：$BOOK_BODY"
            fi
        fi
    else
        fail "发布 booking-service-dev.yaml 失败"
    fi
fi

echo
echo "=== 4. 安全配置：不提交密码与密钥 ==="
if git check-ignore -q .env 2>/dev/null; then
    pass ".env 已被 .gitignore 忽略，不会提交到 Git"
else
    fail ".env 未被 .gitignore 忽略"
fi

if git ls-files --error-unmatch .env >/dev/null 2>&1; then
    fail ".env 已被 Git 跟踪"
else
    pass ".env 未被 Git 跟踪"
fi

if [[ -f .env.example ]]; then
    pass "存在 .env.example 环境变量模板"
else
    fail "缺少 .env.example"
fi

if ! grep -qE 'CzhNacos2026|czh-gym-jwt-secret|GymPass' .env.example 2>/dev/null; then
    pass ".env.example 中不含真实密码/密钥（仅占位符）"
else
    fail ".env.example 中包含真实密码/密钥"
fi

if grep -riEq '^[[:space:]]*(password|secret|token)[[:space:]]*:' \
    config/nacos/*.yaml 2>/dev/null; then
    fail "config/nacos 配置中包含密码/密钥字段"
else
    pass "config/nacos 中的 Nacos 配置不含密码/密钥字段"
fi

echo
echo "=================================================="
echo " 通过: $PASS，失败: $FAIL"
echo "=================================================="

if [[ "$FAIL" -ne 0 ]]; then
    echo "CONFIG TEST FAILED"
    exit 1
fi

echo "CONFIG TEST PASSED"
