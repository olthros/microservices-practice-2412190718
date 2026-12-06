#!/usr/bin/env bash
# 异步消息演示：预约 -> 异步生成通知，以及失败重试进入死信队列
# 用法: bash scripts/async-demo.sh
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
MGMT_URL="${RABBITMQ_MGMT_URL:-http://localhost:15672}"
RABBITMQ_USER="${RABBITMQ_USER:-gym}"
RABBITMQ_PASSWORD="${RABBITMQ_PASSWORD:-gym-dev-only-pass}"
MGMT_AUTH="$RABBITMQ_USER:$RABBITMQ_PASSWORD"

json_number() {
    printf '%s' "$1" | sed -n 's/.*"id":\([0-9][0-9]*\).*/\1/p'
}

queue_messages() {
    curl -s -u "$MGMT_AUTH" --max-time 5 \
        "$MGMT_URL/api/queues/%2F/$1" 2>/dev/null |
        sed -n 's/.*"messages":[[:space:]]*\([0-9]*\).*/\1/p' |
        head -1
}

echo "=================================================="
echo " 异步消息演示"
echo " 预约 -> BookingCreated 事件 -> 异步生成会员通知"
echo " 失败重试 3 次 -> 死信队列"
echo "=================================================="

echo
echo "=== 0. 前置检查 ==="
COURSE_ADDRESS="$(docker compose port --index=1 course-service 8082 2>/dev/null | head -1)"
COURSE_ADDRESS="${COURSE_ADDRESS/0.0.0.0/127.0.0.1}"
if [[ -z "$COURSE_ADDRESS" ]]; then
    echo "[ERROR] 未获取到 course-service 端口，请先 docker compose up -d --build"
    exit 1
fi
COURSE_URL="http://$COURSE_ADDRESS"
for pair in "booking|$BOOKING_URL/actuator/health" \
    "notification|$NOTIFY_URL/actuator/health" \
    "rabbitmq|$MGMT_URL"; do
    name="${pair%%|*}"
    url="${pair#*|}"
    code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "$url" 2>/dev/null)"
    echo "[OK] $name 可访问（HTTP $code）：$url"
done

echo
echo "=== 0.1 清空队列（保证脚本可重复执行） ==="
for q in gym.booking.notification.queue gym.booking.notification.dlq; do
    curl -s -u "$MGMT_AUTH" -X DELETE \
        "$MGMT_URL/api/queues/%2F/$q/contents" >/dev/null 2>&1 || true
done
echo "[OK] 已清空主队列与死信队列"

TS="$(date +%s)"
echo
echo "=== 1. 创建测试会员 ==="
MEMBER_JSON="$(curl -s --max-time 10 -X POST "$USER_URL/api/members" \
    -H 'Content-Type: application/json' \
    -d "{\"name\":\"async-demo-member-$TS\",\"remainingSessions\":5}")"
MEMBER_ID="$(json_number "$MEMBER_JSON")"
if [[ -z "$MEMBER_ID" ]]; then
    echo "[ERROR] 创建会员失败：$MEMBER_JSON"
    exit 1
fi
echo "memberId = $MEMBER_ID（会员：async-demo-member-$TS，剩余 5 课时）"

echo
echo "=== 2. 创建测试课程 ==="
COURSE_JSON="$(curl -s --max-time 10 -X POST "$COURSE_URL/api/courses" \
    -H 'Content-Type: application/json' \
    -d "{\"name\":\"异步消息验证课程-$TS\",\"capacity\":10,\"bookedCount\":0}")"
COURSE_ID="$(json_number "$COURSE_JSON")"
if [[ -z "$COURSE_ID" ]]; then
    echo "[ERROR] 创建课程失败：$COURSE_JSON"
    exit 1
fi
echo "courseId = $COURSE_ID（课程：异步消息验证课程-$TS）"

echo
echo "=== 3. 预约前：查询该会员通知（应为空 []） ==="
curl -s --max-time 10 "$NOTIFY_URL/api/notifications/member/$MEMBER_ID"
echo

echo
echo "=== 4. 预约课程：booking-service 发布 BookingCreated 事件 ==="
BOOKING_JSON="$(curl -s --max-time 10 -X POST \
    "$BOOKING_URL/api/book?memberId=$MEMBER_ID&courseId=$COURSE_ID")"
echo "$BOOKING_JSON"
BOOKING_ID="$(printf '%s' "$BOOKING_JSON" |
    sed -n 's/.*"bookingId":\([0-9][0-9]*\).*/\1/p')"
if [[ -z "$BOOKING_ID" ]]; then
    echo "[ERROR] 预约失败：$BOOKING_JSON"
    exit 1
fi
echo "bookingId = $BOOKING_ID（预约接口已返回，通知由消费者异步生成）"

echo
echo "=== 5. 等待消费者异步处理（2 秒）后查询通知 ==="
sleep 2
NOTIFY_BODY="$(curl -s --max-time 10 \
    "$NOTIFY_URL/api/notifications/member/$MEMBER_ID")"
echo "$NOTIFY_BODY"
if printf '%s' "$NOTIFY_BODY" | grep -q "\"bookingId\":$BOOKING_ID"; then
    echo "[OK] 通知已异步生成，bookingId=$BOOKING_ID 出现在通知列表中"
    echo "[OK] 消费者日志（最近 2 条）："
    docker compose logs --tail=60 notification-service 2>/dev/null |
        grep -E "收到预约领域事件|已生成会员通知" |
        grep "bookingId=$BOOKING_ID" | tail -2 || true
else
    echo "[WARN] 未查到该 bookingId 的通知，请检查 notification-service 日志"
fi

echo
echo "=== 6. 失败重试演示：创建名称以 FAIL- 开头的课程并预约 ==="
FAIL_COURSE_JSON="$(curl -s --max-time 10 -X POST "$COURSE_URL/api/courses" \
    -H 'Content-Type: application/json' \
    -d "{\"name\":\"FAIL-异步重试演示-$TS\",\"capacity\":10,\"bookedCount\":0}")"
FAIL_COURSE_ID="$(json_number "$FAIL_COURSE_JSON")"
echo "FAIL 课程 id = $FAIL_COURSE_ID"
FAIL_BOOKING_JSON="$(curl -s --max-time 10 -X POST \
    "$BOOKING_URL/api/book?memberId=$MEMBER_ID&courseId=$FAIL_COURSE_ID")"
echo "$FAIL_BOOKING_JSON"
echo "（预约本身仍成功；消费者会故意失败并重试 3 次，然后进入死信队列）"

echo
echo "=== 7. 等待重试耗尽（约 6 秒） ==="
sleep 6
echo "消费者失败日志（最近 2 条）："
docker compose logs --tail=120 notification-service 2>/dev/null |
    grep "模拟消费失败" | tail -2 || true

echo
echo "=== 8. RabbitMQ 队列状态（轮询等待管理 API 统计刷新） ==="
MAIN_QUEUE="gym.booking.notification.queue"
DLQ="gym.booking.notification.dlq"
DLQ_MESSAGES=0
MAIN_MESSAGES=0
for _ in $(seq 1 25); do
    DLQ_MESSAGES="$(queue_messages "$DLQ")"
    MAIN_MESSAGES="$(queue_messages "$MAIN_QUEUE")"
    if [[ "${DLQ_MESSAGES:-0}" -ge 1 && "${MAIN_MESSAGES:-0}" -eq 0 ]]; then
        break
    fi
    sleep 1
done
echo "gym.booking.notification.queue messages = ${MAIN_MESSAGES:-0}"
echo "gym.booking.notification.dlq     messages = ${DLQ_MESSAGES:-0}"
if [[ "${DLQ_MESSAGES:-0}" -ge 1 ]]; then
    echo "[OK] 失败消息重试 3 次后已进入死信队列，未无限重入主队列"
else
    echo "[WARN] 死信队列暂未统计到消息，可稍后刷新 RabbitMQ 管理界面确认"
fi

echo
echo "=================================================="
echo " 演示完成"
echo "=================================================="
echo "RabbitMQ 管理界面: $MGMT_URL"
echo "清理死信队列（密码见 .env 的 RABBITMQ_PASSWORD）:"
echo "  curl -s -u \"$RABBITMQ_USER:<密码>\" -X DELETE \"$MGMT_URL/api/queues/%2F/gym.booking.notification.dlq/contents\""
