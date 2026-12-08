#!/usr/bin/env bash
# 应用扩容验证：课程服务（course-service）1 实例 -> 2 实例 -> 停止原实例 -> 恢复并缩容
# 用法: bash scripts/scaling-test.sh
# 说明: 脚本会执行扩容/停实例/恢复/缩容命令，全部业务请求均通过网关（8080）。
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

GATEWAY_URL="${GATEWAY_URL:-http://localhost:8080}"
WAIT_MAX="${WAIT_MAX:-120}"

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
    quoted="$(printf '%s' "$json" | sed -n 's/.*"'"$field"'":"\([^"]*\)".*/\1/p')"
    if [[ -n "$quoted" ]]; then
        printf '%s' "$quoted"
        return 0
    fi
    printf '%s' "$json" | sed -n 's/.*"'"$field"'":\([^,}]*\).*/\1/p'
}

running_ids() {
    docker compose ps -q course-service 2>/dev/null
}

running_count() {
    local ids
    ids="$(running_ids)"
    if [[ -z "$ids" ]]; then
        echo 0
    else
        printf '%s\n' "$ids" | wc -l | tr -d ' '
    fi
}

container_hostname() {
    docker inspect -f '{{.Config.Hostname}}' "$1" 2>/dev/null
}

find_container_by_hostname() {
    local target="$1"
    local id
    for id in $(running_ids); do
        if [[ "$(container_hostname "$id")" == "$target" ]]; then
            printf '%s' "$id"
            return 0
        fi
    done
    return 1
}

wait_running_count() {
    local expected="$1"
    local deadline=$((SECONDS + WAIT_MAX))
    while ((SECONDS < deadline)); do
        if [[ "$(running_count)" == "$expected" ]]; then
            return 0
        fi
        sleep 1
    done
    return 1
}

wait_gateway() {
    local deadline=$((SECONDS + 60))
    while ((SECONDS < deadline)); do
        if [[ "$(curl -s -o /dev/null -w '%{http_code}' \
            --max-time 3 "$GATEWAY_URL/api/health" 2>/dev/null)" == "200" ]]; then
            return 0
        fi
        sleep 1
    done
    return 1
}

login() {
    curl -s --max-time 10 -X POST "$GATEWAY_URL/api/auth/login" \
        -H 'Content-Type: application/json' \
        -d '{"username":"member","password":"root"}' 2>/dev/null
}

create_course() {
    local name="$1"
    curl -s --max-time 10 -X POST "$GATEWAY_URL/api/courses" \
        -H "Authorization: Bearer $TOKEN" \
        -H 'Content-Type: application/json' \
        -d "{\"name\":\"$name\",\"capacity\":10,\"bookedCount\":0}" 2>/dev/null
}

check_course() {
    local course_id="$1"
    curl -s --max-time 10 "$GATEWAY_URL/api/courses/$course_id/check" \
        -H "Authorization: Bearer $TOKEN" 2>/dev/null
}

create_course_retry() {
    local name="$1"
    local deadline=$((SECONDS + WAIT_MAX))
    local body
    while ((SECONDS < deadline)); do
        body="$(create_course "$name")"
        if [[ -n "$(json_value "$body" "id")" ]]; then
            printf '%s' "$body"
            return 0
        fi
        sleep 2
    done
    return 1
}

check_course_retry() {
    local course_id="$1"
    local deadline=$((SECONDS + WAIT_MAX))
    local body
    while ((SECONDS < deadline)); do
        body="$(check_course "$course_id")"
        if [[ "$(json_value "$body" "status")" == "OK" ]]; then
            printf '%s' "$body"
            return 0
        fi
        sleep 1
    done
    return 1
}

echo "=================================================="
echo " 应用扩容验证：course-service"
echo " 入口: $GATEWAY_URL（网关）  数据: mysql-course / course_db"
echo "=================================================="

echo
echo "=== 0. 前置检查 ==="
command -v docker >/dev/null 2>&1 || {
    echo "[FAIL] 未找到 docker"
    exit 1
}
wait_gateway || {
    echo "[FAIL] 网关未就绪：$GATEWAY_URL/api/health"
    exit 1
}
echo "[OK] 网关可访问：$GATEWAY_URL/api/health"

LOGIN_BODY="$(login)"
TOKEN="$(json_value "$LOGIN_BODY" "accessToken")"
if [[ -z "$TOKEN" ]]; then
    echo "[FAIL] 登录失败：$LOGIN_BODY"
    exit 1
fi
echo "[OK] 登录成功（member）"

echo
echo "--- 缩容到单实例作为基线 ---"
docker compose up -d --scale course-service=1 >/dev/null 2>&1
if wait_running_count 1; then
    echo "[OK] course-service 单实例运行（${SECONDS}s 内就绪）"
else
    echo "[FAIL] 单实例启动超时"
    exit 1
fi

echo
echo "=== 1. 单实例基线：新建一条带实验标识的课程 ==="
TS="$(date +%Y%m%d-%H%M%S)"
NAME1="scaling-demo-$TS"
BODY1="$(create_course_retry "$NAME1")" || {
    echo "[FAIL] 通过网关创建课程失败"
    exit 1
}
ID1="$(json_value "$BODY1" "id")"
CHECK1="$(check_course_retry "$ID1")" || {
    echo "[FAIL] 通过网关读取课程失败：$CHECK1"
    exit 1
}
INST1="$(json_value "$CHECK1" "instanceId")"
CONTAINER1="$(find_container_by_hostname "${INST1%%:*}")" || {
    echo "[FAIL] 未能根据 instanceId=$INST1 找到对应容器"
    exit 1
}
echo "课程记录：id=$ID1 name=$NAME1 capacity=$(json_value "$CHECK1" "capacity")"
echo "处理实例：instanceId=$INST1"
echo "原容器：hostname=$(container_hostname "$CONTAINER1")"
echo "原容器 ID：$CONTAINER1"
echo "实例数量：$(running_count)"

if [[ "$(json_value "$CHECK1" "courseName")" == "$NAME1" &&
    "$(json_value "$CHECK1" "capacity")" == "10" ]]; then
    pass "单实例基线：课程 id=$ID1 创建并读取成功，字段一致"
else
    fail "单实例基线：字段不一致（$CHECK1）"
fi

echo
echo "=== 2. 扩容到 2 个实例 ==="
docker compose up -d --scale course-service=2 >/dev/null 2>&1
START_SECONDS=$SECONDS
if wait_running_count 2; then
    echo "[OK] 两个实例已运行（等待 $((SECONDS - START_SECONDS))s）"
else
    echo "[FAIL] 双实例启动超时"
    exit 1
fi
for id in $(running_ids); do
    echo "  container=$id"
    echo "    hostname=$(container_hostname "$id")  instanceId=$(container_hostname "$id"):8082"
done

echo "--- 重复通过网关读取同一条记录，观察处理实例 ---"
declare -A INST_COUNT=()
declare -A INST_BODY=()
DEADLINE=$((SECONDS + WAIT_MAX))
while ((SECONDS < DEADLINE)); do
    BODY="$(check_course "$ID1")"
    INST="$(json_value "$BODY" "instanceId")"
    if [[ -n "$INST" ]]; then
        INST_COUNT["$INST"]=$(( ${INST_COUNT["$INST"]:-0} + 1 ))
        if [[ -z "${INST_BODY["$INST"]:-}" ]]; then
            INST_BODY["$INST"]="$BODY"
            echo "  发现实例：$INST"
        fi
    fi
    if [[ "${#INST_COUNT[@]}" -ge 2 ]]; then
        break
    fi
    sleep 1
done

if [[ "${#INST_COUNT[@]}" -ge 2 ]]; then
    pass "扩容后：同一条记录被 2 个实例处理（${!INST_COUNT[*]}）"
else
    fail "扩容后只观察到 1 个实例处理请求（${!INST_COUNT[*]}）"
fi
for inst in "${!INST_COUNT[@]}"; do
    echo "  $inst 响应次数=${INST_COUNT["$inst"]} 返回：${INST_BODY["$inst"]}"
done

BOTH_OK=1
for inst in "${!INST_BODY[@]}"; do
    BODY="${INST_BODY["$inst"]}"
    [[ "$(json_value "$BODY" "courseId")" == "$ID1" ]] || BOTH_OK=0
    [[ "$(json_value "$BODY" "courseName")" == "$NAME1" ]] || BOTH_OK=0
    [[ "$(json_value "$BODY" "capacity")" == "10" ]] || BOTH_OK=0
done
if [[ "$BOTH_OK" == "1" ]]; then
    pass "两个实例读取到同一份业务数据（id=$ID1 name=$NAME1 capacity=10）"
else
    fail "两个实例读取到的业务数据不一致"
fi

echo
echo "=== 3. 停止原实例（扩容前的容器）并等待网关发现刷新 ==="
echo "停止 container=${CONTAINER1:0:12}...（instanceId=$INST1）"
docker stop "$CONTAINER1" >/dev/null 2>&1 || {
    echo "[FAIL] 停止原容器失败"
    exit 1
}
FOLLOW_SECONDS=$SECONDS
NEW_INST=""
declare -A FAILOVER_INST=()
DEADLINE=$((SECONDS + WAIT_MAX))
while ((SECONDS < DEADLINE)); do
    BODY="$(check_course "$ID1")"
    INST="$(json_value "$BODY" "instanceId")"
    STATUS="$(json_value "$BODY" "status")"
    if [[ "$STATUS" == "OK" && -n "$INST" && "$INST" != "$INST1" ]]; then
        NEW_INST="$INST"
        break
    fi
    sleep 1
done
if [[ -n "$NEW_INST" ]]; then
    echo "[OK] 网关刷新完成（等待 $((SECONDS - FOLLOW_SECONDS))s），剩余实例：$NEW_INST"
    pass "停止原实例后：网关转发到剩余实例 $NEW_INST"
else
    fail "停止原实例后：等待 ${WAIT_MAX}s 仍未转发到剩余实例"
fi

BODY1B="$(check_course_retry "$ID1")" || true
if [[ "$(json_value "$BODY1B" "courseName")" == "$NAME1" &&
    "$(json_value "$BODY1B" "capacity")" == "10" ]]; then
    pass "停止原实例后：仍能读取原记录 id=$ID1（name=$NAME1）"
    echo "  读取结果：$BODY1B"
else
    fail "停止原实例后：读取原记录失败（$BODY1B）"
fi

NAME2="scaling-demo-$TS-2"
BODY2="$(create_course_retry "$NAME2")" || {
    echo "[FAIL] 停止原实例后：新建记录失败"
    exit 1
}
ID2="$(json_value "$BODY2" "id")"
CHECK2="$(check_course_retry "$ID2")" || true
INST2="$(json_value "$CHECK2" "instanceId")"
echo "新建记录：id=$ID2 name=$NAME2 处理实例=$INST2"
if [[ "$(json_value "$CHECK2" "courseName")" == "$NAME2" &&
    "$(json_value "$CHECK2" "capacity")" == "10" &&
    "$(running_count)" == "1" ]]; then
    pass "剩余单个实例完成写入与读取（id=$ID2），运行实例数=1"
else
    fail "剩余实例读写失败（$CHECK2，运行实例数=$(running_count)）"
fi

echo
echo "=== 4. 恢复原实例并缩容到 1 个实例 ==="
echo "启动原容器 ${CONTAINER1:0:12}..."
docker start "$CONTAINER1" >/dev/null 2>&1 || true
RESUME_SECONDS=$SECONDS
if wait_running_count 2; then
    echo "[OK] 原实例已恢复（等待 $((SECONDS - RESUME_SECONDS))s），当前 2 个实例"
else
    echo "[FAIL] 恢复原实例超时"
fi

docker compose up -d --scale course-service=1 >/dev/null 2>&1
SCALE_DOWN_SECONDS=$SECONDS
if wait_running_count 1; then
    echo "[OK] 已缩容到 1 个实例（等待 $((SECONDS - SCALE_DOWN_SECONDS))s）"
else
    echo "[FAIL] 缩容超时"
fi

FINAL_INST=""
for id in "$ID1" "$ID2"; do
    BODY="$(check_course_retry "$id")" || {
        fail "缩容后读取记录失败：id=$id"
        continue
    }
    FINAL_INST="$(json_value "$BODY" "instanceId")"
    EXPECTED_NAME="$( [ "$id" = "$ID1" ] && echo "$NAME1" || echo "$NAME2" )"
    if [[ "$(json_value "$BODY" "courseName")" == "$EXPECTED_NAME" &&
        "$(json_value "$BODY" "capacity")" == "10" ]]; then
        pass "缩容后：记录 id=$id 仍存在，关键字段一致（instanceId=$FINAL_INST）"
    else
        fail "缩容后：记录 id=$id 字段不一致（$BODY）"
    fi
done

echo
echo "=== 5. 汇总 ==="
echo "通过: $PASS，失败: $FAIL"
if [[ "$FAIL" -ne 0 ]]; then
    echo "SCALING TEST FAILED"
    exit 1
fi
echo "SCALING TEST PASSED"
