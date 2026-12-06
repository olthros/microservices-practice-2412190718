# 异步消息与领域事件设计（week-11）

本项目在健身房预约系统中引入 RabbitMQ，用**领域事件**解耦「预约成功」后的跨服务业务流程：
booking-service 完成预约后发布事件，notification-service 异步消费并生成会员通知。
用户预约请求只依赖预约主流程，通知发送的延迟或失败不再阻塞预约。

## 1. 场景与事件设计

| 项目 | 内容 |
| :--- | :--- |
| 业务场景 | 会员预约课程成功后，异步生成「预约成功」会员通知（模拟短信/站内信） |
| 事件名称 | `BookingCreated`（预约成功领域事件） |
| 生产者服务 | `booking-service`（预约成功后发布） |
| 消费者服务 | `notification-service`（消费事件，写入通知表并记录发送日志） |
| 解耦效果 | 通知发送（短信/邮件网关）失败或变慢不会影响预约主流程；新增通知类消费者无需修改 booking-service |

事件消息体（JSON 示例，RabbitMQ 消息实际内容）：

```json
{
  "eventId": "2f0c8d2e-7c7a-4b1e-9f0a-6f9a3c2b1d55",
  "eventType": "BookingCreated",
  "occurredAt": "2026-12-06T01:23:45.678+00:00",
  "bookingId": 42,
  "memberId": 7,
  "memberName": "张三",
  "courseId": 3,
  "courseName": "瑜伽入门",
  "bookedCount": 12
}
```

字段说明：

| 字段 | 说明 |
| :--- | :--- |
| eventId | 事件唯一 id（UUID），消费端用它做幂等 |
| eventType | 事件类型，固定 `BookingCreated` |
| occurredAt | 事件发生时间（预约成功时间附近） |
| bookingId | booking_db.bookings 主键 |
| memberId / memberName | 会员 id 与姓名（消息内快照，避免消费端回调用户服务） |
| courseId / courseName | 课程 id 与名称（消息内快照） |
| bookedCount | 预约成功时课程已约人数（快照，便于通知文案展示） |

## 2. RabbitMQ 拓扑

| 名称 | 类型 | 说明 |
| :--- | :--- | :--- |
| `gym.booking.events` | Topic Exchange | 预约领域事件总线（生产者声明） |
| `gym.booking.created` | Routing Key | 预约成功事件的 routing key |
| `gym.booking.notification.queue` | Durable Queue | 通知服务消费队列，绑定 `gym.booking.created` |
| `gym.booking.events.dlx` | Topic Exchange | 死信交换机 |
| `gym.booking.notification.dlq` | Durable Queue | 死信队列，重试 3 次仍失败的消息进入这里 |
| `gym.booking.notification.dlq` | Routing Key | 死信路由键 |

拓扑关系：

```text
booking-service
    └─ publish(BookingCreated, routingKey=gym.booking.created)
           │
           ▼
   gym.booking.events (topic)
           │  binding: gym.booking.created
           ▼
   gym.booking.notification.queue ──消费成功──▶ notification_db.notifications
           │
           │ 消费失败重试 3 次后仍失败（requeue=false）
           ▼
   gym.booking.events.dlx ──▶ gym.booking.notification.dlq
```

- 队列名称带业务含义（`gym.booking.notification.queue`），不使用 `test` 之类泛化名称。
- 交换机 / 队列 / routing key 通过 Nacos 配置（`app.messaging.*`，Data ID
  `booking-service-dev.yaml` 与 `notification-service-dev.yaml`）集中管理，可按环境区分。
- 生产者和消费者各自声明同一份消息契约 DTO（`com.zjgsu.czh.messaging.BookingCreatedEvent`），
  同包名同字段，便于 JSON 反序列化；无需额外共享模块。

## 3. 可靠性处理

生产端（booking-service）：

- `spring.rabbitmq.publisher-confirm-type: correlated` 开启发布确认，
  `publisher-returns: true` 开启不可路由返回；确认 NACK / 消息不可路由时打印错误日志；
- 发布异常（Broker 不可用等）只记录错误日志，**不回滚预约主流程**：
  预约成功与否由本地事务和课程扣减决定，通知可以失败（生产中可配合事务性发件箱 + 定时补偿）。
- 发布成功日志包含 eventId / bookingId，便于追踪。

消费端（notification-service）：

- 监听容器开启本地重试：最多 3 次（500ms → 1s → 2s 退避）；
- 重试耗尽后 `default-requeue-rejected=false`，消息被拒绝并进入死信队列，避免无限重入；
- 消费幂等：`notifications.event_id` 唯一约束 + 先查后写，重复投递只生成一条通知；
- 消费日志记录「收到事件 / 已生成通知 / 重复事件忽略」，死信消息可用管理界面查看。

演示失败重试（作业验证用）：当课程名以 `FAIL-` 开头时，消费者故意抛出异常
（配置项 `app.messaging.fail-on-course-prefix`，默认 `FAIL-`），
用于在 `scripts/message-test.sh` 中验证「重试 3 次 → 进入死信队列 → 不生成通知」。
生产环境应移除该演示逻辑。

## 4. 运行与验证

启动（RabbitMQ 编排在根目录 `compose.yaml`）：

```bash
docker compose up -d --build
bash scripts/config-init.sh
```

- RabbitMQ 管理界面：<http://localhost:15672/>，账号见 `.env`
  （`RABBITMQ_USER` / `RABBITMQ_PASSWORD`，compose 中 `RABBITMQ_DEFAULT_USER/PASS` 注入）；
- 通知查询接口：`GET http://localhost:8084/api/notifications/member/{memberId}`、
  `GET http://localhost:8084/api/notifications`（网关 `/api/notifications/**` 需 JWT）。

一次完整流程验证：

```bash
# 创建会员与课程 -> 预约 -> 等待异步通知（脚本内含队列/死信/日志断言）
bash scripts/message-test.sh
```

手动验证示例：

```bash
# 1) 预约（POST /api/book）
curl -X POST "http://localhost:8083/api/book?memberId=1&courseId=1"
# 2) 稍等 1~2 秒后查询通知（预约主响应里没有通知，异步生成）
curl -s "http://localhost:8084/api/notifications/member/1"
# 3) RabbitMQ 管理界面查看 gym.booking.notification.queue 的消费速率与消息数
```

## 5. 局限与后续改进

- 当前消费失败仅重试 3 次后进入死信队列，需人工或补偿任务处理死信；
- 生产环境建议增加事务性发件箱（outbox）保证「预约落库」与「事件发布」的一致性，
  并为死信队列增加告警；
- 通知发送目前用日志模拟，可替换为短信 / 邮件 / 站内信网关。
