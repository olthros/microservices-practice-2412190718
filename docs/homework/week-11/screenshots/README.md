# week-11 截图指引

本目录存放「异步消息」作业的验收截图（PNG/JPG）。
以下命令均在项目根目录（`/home/olthros/microservices-practice-2412190718`）执行。

## 准备：启动环境

```bash
docker compose up -d --build
bash scripts/config-init.sh
```

RabbitMQ 管理界面：<http://localhost:15672/>，账号为 `.env` 中的
`RABBITMQ_USER` / `RABBITMQ_PASSWORD`（默认 `gym` / 见 `.env`）。

## 截图 1：RabbitMQ 队列列表（可观察证据）

1. 浏览器打开 <http://localhost:15672/> 并登录；
2. 顶部「Queues and Streams」标签页；
3. 应看到两个队列：
   - `gym.booking.notification.queue`（消费者 1、消息数 0）
   - `gym.booking.notification.dlq`（死信队列）
4. 截图保存为 `01-rabbitmq-queues.png`。

## 截图 2：主队列详情（绑定与消费者）

1. 在队列列表点击 `gym.booking.notification.queue`；
2. 展开「Bindings」，应看到绑定到 `gym.booking.events`，routing key `gym.booking.created`；
3. 「Consumers」区域能看到 notification-service 的消费者；
4. 截图保存为 `02-rabbitmq-queue-binding.png`。

## 截图 3：服务日志（消息发送与消费）

```bash
docker compose logs --tail=200 notification-service | grep -E "收到预约领域事件|已生成会员通知"
docker compose logs --tail=200 booking-service | grep "已发布领域事件"
```

应能看到：
- booking-service：`已发布领域事件 eventType=BookingCreated ... eventId=... bookingId=...`
- notification-service：`收到预约领域事件 ...` → `已生成会员通知 ...`

截图保存为 `03-consumer-logs.png`（把两条命令输出都截进来）。

## 截图 4：失败重试 + 死信队列

```bash
# 运行验收脚本（会自动制造一次消费失败，并验证死信）
bash scripts/message-test.sh
```

或手动验证：

```bash
# 创建一个名称以 FAIL- 开头的课程并预约（消费者会故意失败重试）
curl -s -X POST "http://$(docker compose port --index=1 course-service 8082 | sed 's/0.0.0.0/127.0.0.1')/api/courses" \
  -H 'Content-Type: application/json' \
  -d '{"name":"FAIL-异步重试演示","capacity":10,"bookedCount":0}'
# 再调用 /api/book 预约该课程，约 5 秒后查看：
docker compose logs --tail=100 notification-service | grep "模拟消费失败"
# RabbitMQ 管理界面中 gym.booking.notification.dlq 的消息数应变为 1
```

截图保存为 `04-retry-and-dlq.png`（消费失败日志 + 死信队列消息数）。

## 截图 5：测试脚本全部通过

```bash
bash scripts/message-test.sh
```

截取脚本输出末尾的：

```text
通过: 13，失败: 0
MESSAGE TEST PASSED
```

截图保存为 `05-message-test-passed.png`。

## 截图 6：API 调用后异步结果变化（第 3 题证据，推荐）

直接运行辅助脚本（自动创建会员/课程、预约、查询异步通知、演示失败重试与死信）：

```bash
bash scripts/async-demo.sh
```

脚本会打印：
- 预约前通知为空 `[]`；
- 预约响应（bookingId）；
- 2 秒后的通知 JSON（证明异步生成）；
- 失败重试日志；
- 主队列与死信队列消息数。

截图保存为 `06-api-async-result.png`（脚本输出整体截图即可）。
运行后刷新 RabbitMQ 管理界面，`gym.booking.notification.dlq` 中应有 1 条消息，
可同时截图为 `07-dlq-message.png`；截完清理：

```bash
curl -s -u gym:<密码> -X DELETE "http://localhost:15672/api/queues/%2F/gym.booking.notification.dlq/contents"
```

## 提交提醒

- 第 1、2、3、4 小项的附件框都可上传 1-5 张截图；
- 建议第 1 项配「设计/队列」截图，第 2 项配「日志/队列详情」，第 3 项配「日志 + 死信」，
  第 4 项配「message-test.sh 通过」；
- 截图要能看清命令与输出，文件名建议与上面一致。
