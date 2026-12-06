#!/usr/bin/env bash
# 异步消息验收：预约 -> 发布事件 -> 消费通知，覆盖失败重试与死信队列
# 用法: bash scripts/message-test.sh
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ -f .env ]]; then
    set -a
    # shellcheck disable=SC1091
    source .env
    set +a
fi

BOOKING_URL="${BOOKING_URL:-http://localhost:8083}"
USER_URL="${USER_URL:-http://localhost:8081}"
NOTIFY_URL="${NOTIFY_URL:-http://localhost:8084}"
GATEWAY_URL="${GATEWAY_URL:-http://localhost:8080}"
RABBITMQ_MGMT_URL="${RABBITMQ_MGMT_URL:-http://localhost:15672}"
RABBITMQ_USER="${RABBITMQ_USER:-gym}"
RABBITMQ_PASSWORD="${RABBITMQ_PASSWORD:-gym-dev-only-pass}"
QUEUE_NAME="gym.booking.notification.queue"
DLQ_NAME="gym.booking.notification.dlq"

PASS=0
FAIL=0

pass() {
    PASS=$((PASS + 1))
    echo "[PASS] $1"
}

fail() {
    FAIL=$((FAIL + 1))
    echo "[FAIL] $1"
}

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

mgmt() {
    curl -s -u "$RABBITMQ_USER:$RABBITMQ_PASSWORD" --max-time 5 "$@" 2>/dev/null || true
}

queue_json() {
    mgmt "$RABBITMQ_MGMT_URL/api/queues/%2F/$1"
}

queue_field() {
    queue_json "$1" |
        sed -n 's/.*"'"$2"'":[[:space:]]*\([0-9]*\).*/\1/p' |
        head -1
}

purge_queue() {
    mgmt -X DELETE "$RABBITMQ_MGMT_URL/api/queues/%2F/$1/contents" \
        >/dev/null 2>&1 || true
}

wait_http_200() {
    local name="$1"
    local url="$2"
    local timeout="${3:-60}"
    local i
    for ((i = 1; i <= timeout; i++)); do
        if [[ "$(curl -s -o /dev/null -w '%{http_code}' \
            --max-time 3 "$url" 2>/dev/null)" == "200" ]]; then
            echo "[OK] $name 就绪（等待 ${i}s）：$url"
            return 0
        fi
        sleep 1
    done
    echo "[FAIL] $name 未就绪：$url"
    return 1
}

echo "=================================================="
echo " RabbitMQ 异步消息验收"
echo " booking:     $BOOKING_URL"
echo " notification:$NOTIFY_URL"
echo " rabbitmq:    $RABBITMQ_MGMT_URL"
echo "=================================================="

echo
echo "=== 0. 前置检查 ==="
command -v curl >/dev/null 2>&1 || {
    echo "[FAIL] 未找到 curl"
    exit 1
}
[[ -n "${RABBITMQ_PASSWORD:-}" ]] || {
    echo "[FAIL] RABBITMQ_PASSWORD 未设置：请在 .env 中配置 RabbitMQ 账号密码"
    exit 1
}

wait_http_200 "booking-service" "$BOOKING_URL/actuator/health" 30 || exit 1
wait_http_200 "notification-service" "$NOTIFY_URL/actuator/health" 60 || exit 1
[[ "$(mgmt -o /dev/null -w '%{http_code}' "$RABBITMQ_MGMT_URL/api/overview")" == "200" ]] ||
    {
        echo "[FAIL] RabbitMQ 管理接口不可用：$RABBITMQ_MGMT_URL"
        exit 1
    }
echo "[OK] RabbitMQ 管理接口可用"

# notification-service 是否已加载 Nacos 配置（含队列名）
NOTIFY_CONFIG="$(curl -s --max-time 5 "$NOTIFY_URL/api/config")"
if [[ "$(json_value "$NOTIFY_CONFIG" "app.config.marker")" != "nacos-notification-service-dev" ]]; then
    echo "[WARN] notification-service 尚未加载 Nacos 配置，尝试发布配置..."
    bash scripts/config-init.sh >/dev/null 2>&1 || true
    for ((i = 1; i <= 30; i++)); do
        sleep 1
        NOTIFY_CONFIG="$(curl -s --max-time 5 "$NOTIFY_URL/api/config")"
        [[ "$(json_value "$NOTIFY_CONFIG" "app.config.marker")" == "nacos-notification-service-dev" ]] && break
    done
fi
if [[ "$(json_value "$NOTIFY_CONFIG" "app.config.marker")" == "nacos-notification-service-dev" ]]; then
    pass "notification-service 已加载 Nacos 配置（队列=$(json_value "$NOTIFY_CONFIG" "app.messaging.queue")）"
else
    fail "notification-service 未加载 Nacos 配置（请先执行 bash scripts/config-init.sh）"
    exit 1
fi

echo
echo "=== 0.1 清理队列，保证脚本可重复执行 ==="
if printf '%s' "$(queue_json "$QUEUE_NAME")" | grep -q "\"name\":\"$QUEUE_NAME\""; then
    purge_queue "$QUEUE_NAME"
    purge_queue "$DLQ_NAME"
    echo "[OK] 已清空 $QUEUE_NAME 与 $DLQ_NAME"
else
    echo "[WARN] 队列 $QUEUE_NAME 尚不存在（消费者未声明），继续执行"
fi

echo
echo "=== 1. 准备测试会员与课程 ==="
TS="$(date +%s)"
MEMBER_BODY="$(curl -s --max-time 10 -X POST "$USER_URL/api/members" \
    -H 'Content-Type: application/json' \
    -d "{\"name\":\"async-member-$TS\",\"remainingSessions\":5}")"
MEMBER_ID="$(json_value "$MEMBER_BODY" "id")"

COURSE_ADDRESS="$(docker compose port --index=1 course-service 8082 2>/dev/null |
    head -n 1 || true)"
COURSE_ADDRESS="${COURSE_ADDRESS/0.0.0.0/127.0.0.1}"
if [[ -z "$COURSE_ADDRESS" ]]; then
    fail "未获取到 course-service 宿主机端口"
    exit 1
fi
COURSE_URL="http://$COURSE_ADDRESS"

COURSE_BODY="$(curl -s --max-time 10 -X POST "$COURSE_URL/api/courses" \
    -H 'Content-Type: application/json' \
    -d "{\"name\":\"异步消息验证课程-$TS\",\"capacity\":10,\"bookedCount\":0}")"
COURSE_ID="$(json_value "$COURSE_BODY" "id")"

if [[ "$MEMBER_ID" =~ ^[0-9]+$ && "$COURSE_ID" =~ ^[0-9]+$ ]]; then
    pass "测试数据就绪：memberId=$MEMBER_ID courseId=$COURSE_ID"
else
    fail "创建测试数据失败：$MEMBER_BODY / $COURSE_BODY"
    exit 1
fi

echo
echo "=== 2. 预约课程：触发生产者发布 BookingCreated 事件 ==="
BOOKING_BODY="$(curl -s --max-time 10 -X POST \
    "$BOOKING_URL/api/book?memberId=$MEMBER_ID&courseId=$COURSE_ID")"
BOOKING_ID="$(json_value "$BOOKING_BODY" "bookingId")"
if [[ "$(json_value "$BOOKING_BODY" "status")" == "SUCCESS" &&
    "$BOOKING_ID" =~ ^[0-9]+$ ]]; then
    pass "预约成功 bookingId=$BOOKING_ID（booking-service 已发布领域事件）"
    echo "  预约响应：$BOOKING_BODY"
else
    fail "预约失败：$BOOKING_BODY"
    exit 1
fi

echo
echo "=== 3. 等待消费者异步生成通知 ==="
NOTIFY_BODY=""
FOUND=0
for ((i = 1; i <= 30; i++)); do
    NOTIFY_BODY="$(curl -s --max-time 5 \
        "$NOTIFY_URL/api/notifications/member/$MEMBER_ID")"
    if printf '%s' "$NOTIFY_BODY" | grep -q "\"bookingId\":$BOOKING_ID"; then
        echo "  [OK] 第 ${i}s 观察到异步结果"
        FOUND=1
        break
    fi
    sleep 1
done

if [[ "$FOUND" == "1" ]]; then
    pass "消费者异步生成会员通知（bookingId=$BOOKING_ID）"
    echo "  通知内容：$(printf '%s' "$NOTIFY_BODY" | head -c 400)"
    NOTIFY_ID="$(json_value "$NOTIFY_BODY" "notificationId")"
    [[ -n "$NOTIFY_ID" ]] && pass "通知记录已落库 notificationId=$NOTIFY_ID" ||
        fail "通知记录缺少 notificationId"
    [[ "$(json_value "$NOTIFY_BODY" "memberId")" == "$MEMBER_ID" ]] &&
        pass "通知中的 memberId 与请求一致" ||
        fail "通知中的 memberId 不一致"
else
    fail "30 秒内未观察到异步通知（检查 notification-service 日志）"
fi

echo
echo "=== 4. 网关 + JWT 查询异步结果 ==="
TOKEN="$(curl -s --max-time 10 -X POST "$GATEWAY_URL/api/auth/login" \
    -H 'Content-Type: application/json' \
    -d '{"username":"member","password":"root"}' |
    sed -n 's/.*"accessToken":"\([^"]*\)".*/\1/p')"
if [[ -n "$TOKEN" ]]; then
    GW_CODE="$(curl -s -o /tmp/gw-notify.json -w '%{http_code}' --max-time 10 \
        "$GATEWAY_URL/api/notifications/member/$MEMBER_ID" \
        -H "Authorization: Bearer $TOKEN")"
    if [[ "$GW_CODE" == "200" ]] &&
        grep -q "\"bookingId\":$BOOKING_ID" /tmp/gw-notify.json; then
        pass "通过网关 /api/notifications/member/{id} 可查询异步结果"
    else
        fail "网关查询通知失败：HTTP $GW_CODE"
    fi
else
    fail "登录获取 JWT 失败"
fi

echo
echo "=== 5. RabbitMQ 队列可观察证据 ==="
MAIN_QUEUE_JSON="$(queue_json "$QUEUE_NAME")"
if printf '%s' "$MAIN_QUEUE_JSON" | grep -q "\"name\":\"$QUEUE_NAME\""; then
    pass "队列存在：$QUEUE_NAME"
    echo "  队列名: $(json_value "$MAIN_QUEUE_JSON" "name")"
    echo "  消费者数: $(queue_field "$QUEUE_NAME" "consumers")"
    echo "  当前消息数: $(queue_field "$QUEUE_NAME" "messages")"
    echo "  累计投递(deliver): $(printf '%s' "$MAIN_QUEUE_JSON" | sed -n 's/.*"deliver":[[:space:]]*\([0-9]*\).*/\1/p' | head -1)"
    echo "  累计确认(deliver_get): $(printf '%s' "$MAIN_QUEUE_JSON" | sed -n 's/.*"deliver_get":[[:space:]]*\([0-9]*\).*/\1/p' | head -1)"
else
    fail "队列不存在：$QUEUE_NAME"
fi

echo
echo "=== 6. 失败重试 + 死信队列验证（课程名以 FAIL- 开头） ==="
FAIL_COURSE_BODY="$(curl -s --max-time 10 -X POST "$COURSE_URL/api/courses" \
    -H 'Content-Type: application/json' \
    -d "{\"name\":\"FAIL-异步重试演示-$TS\",\"capacity\":10,\"bookedCount\":0}")"
FAIL_COURSE_ID="$(json_value "$FAIL_COURSE_BODY" "id")"

if [[ "$FAIL_COURSE_ID" =~ ^[0-9]+$ ]]; then
    FAIL_BOOKING_BODY="$(curl -s --max-time 10 -X POST \
        "$BOOKING_URL/api/book?memberId=$MEMBER_ID&courseId=$FAIL_COURSE_ID")"
    FAIL_BOOKING_ID="$(json_value "$FAIL_BOOKING_BODY" "bookingId")"
    pass "失败演示预约已创建 bookingId=$FAIL_BOOKING_ID（预约主流程不受消费失败影响）"

    echo "  等待消费者重试（3 次）并进入死信队列..."
    DLQ_MESSAGES=0
    for ((i = 1; i <= 20; i++)); do
        sleep 1
        DLQ_MESSAGES="$(queue_field "$DLQ_NAME" "messages")"
        [[ "${DLQ_MESSAGES:-0}" -ge 1 ]] && break
    done

    if [[ "${DLQ_MESSAGES:-0}" -ge 1 ]]; then
        pass "重试耗尽后消息进入死信队列 $DLQ_NAME（messages=$DLQ_MESSAGES）"
    else
        fail "死信队列未收到失败消息（messages=${DLQ_MESSAGES:-0}）"
    fi

    if [[ "$(queue_field "$QUEUE_NAME" "messages")" == "0" ]]; then
        pass "主队列已无积压消息（失败消息已死信，未无限重入队列）"
    else
        fail "主队列仍有积压消息：$(queue_field "$QUEUE_NAME" "messages")"
    fi

    NOTIFY_AFTER_FAIL="$(curl -s --max-time 5 \
        "$NOTIFY_URL/api/notifications/member/$MEMBER_ID")"
    if printf '%s' "$NOTIFY_AFTER_FAIL" | grep -q "\"bookingId\":$FAIL_BOOKING_ID"; then
        fail "消费失败的事件不应生成通知，但查询到了通知"
    else
        pass "消费失败的事件未生成通知（业务结果符合预期）"
    fi

    CONSUMER_ERRORS="$(docker compose logs --since 10m notification-service 2>/dev/null |
        grep -c "模拟消费失败" || true)"
    if [[ "${CONSUMER_ERRORS:-0}" -ge 1 ]]; then
        pass "消费者日志记录了失败原因（模拟消费失败，共 ${CONSUMER_ERRORS} 条）"
    else
        fail "消费者日志中没有失败记录"
    fi

    purify_note=""
    purge_queue "$DLQ_NAME"
else
    fail "创建失败演示课程失败：$FAIL_COURSE_BODY"
fi

echo
echo "=== 7. 消费者日志证据 ==="
docker compose logs --tail=400 notification-service 2>/dev/null |
    grep -E "收到预约领域事件|已生成会员通知|重复的领域事件" |
    tail -n 6 || echo "（未找到日志）"

echo
echo "=================================================="
echo " 通过: $PASS，失败: $FAIL"
echo "=================================================="

if [[ "$FAIL" -ne 0 ]]; then
    echo "MESSAGE TEST FAILED"
    exit 1
fi

echo "MESSAGE TEST PASSED"
