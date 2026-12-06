# 第十一次作业：异步消息（RabbitMQ）

本作业在健身房微服务系统中引入 RabbitMQ，用**领域事件**解耦「预约成功」后的跨服务业务流程：
booking-service 作为生产者发布 `BookingCreated` 事件，新增的 notification-service 作为消费者
异步生成会员通知。消息生产者和消费者代码分别在 `services/booking-service/` 与
`services/notification-service/`，RabbitMQ 编排写入根目录 `compose.yaml`，
设计说明见 `docs/messaging.md`，验证脚本为 `scripts/message-test.sh`。

## 一、设计领域事件（25%）

### 1. 完成结果

- 选择「宠物医院：预约创建后发送通知」同类场景：**会员预约课程成功后异步生成预约通知**；
- 生产者：`booking-service`（预约成功后发布事件，预约主流程不等待通知）；
- 消费者：`notification-service`（订阅事件，写入 `notification_db.notifications` 并记录“发送”日志）；
- 事件：`BookingCreated`；
- Exchange：`gym.booking.events`（Topic）；
- Queue：`gym.booking.notification.queue`（绑定 routing key `gym.booking.created`）；
- 死信：`gym.booking.events.dlx` → `gym.booking.notification.dlq`。

消息 JSON 示例（完整字段说明见 `docs/messaging.md`）：

```json
{
  "eventId": "5b2a410d-8ecf-474a-85d5-8e01dcaf1b37",
  "eventType": "BookingCreated",
  "occurredAt": "2026-12-06T01:15:51.102410747Z",
  "bookingId": 30,
  "memberId": 8,
  "memberName": "async-member-1796519750",
  "courseId": 8,
  "courseName": "异步消息验证课程-1796519750",
  "bookedCount": 1
}
```

### 2. 验证方法（实际运行命令与结果）

```bash
# 发布 Nacos 配置（app.messaging.* / 队列名等）
bash scripts/config-init.sh

# 启动后查看 notification-service 实际生效的消息配置
curl -s http://localhost:8084/api/config
```

实际输出：

```json
{"service":"notification-service","dataId":"notification-service-dev.yaml","group":"PERSONAL_GROUP",
 "values":{"app.env":"dev","app.config.marker":"nacos-notification-service-dev",
           "app.messaging.exchange":"gym.booking.events",
           "app.messaging.queue":"gym.booking.notification.queue",
           "app.messaging.routing-key":"gym.booking.created",
           "app.messaging.dead-letter-queue":"gym.booking.notification.dlq"}}
```

启动后 RabbitMQ 中自动声明并绑定了队列（管理 API 查询）：

```bash
curl -s -u gym:****** "http://localhost:15672/api/queues/%2F" | grep -o '"name":"[^"]*"'
# "name":"gym.booking.notification.dlq"
# "name":"gym.booking.notification.queue"
```

### 3. 关键结论

- 事件只包含必要快照（预约号、会员/课程 id 与名称、已约人数），消费者无需回调其他服务；
- 队列名带业务含义（`gym.booking.notification.queue`），没有使用 `test` 之类泛化名称；
- 交换机 / 队列 / routing key 通过 Nacos 配置集中管理，可按环境区分；
- 生产者与消费者各自保留同包名消息契约 DTO，消息 JSON 可直接反序列化。

## 二、集成 RabbitMQ（30%）

### 1. 完成结果

- `compose.yaml` 新增 `rabbitmq:4.3.6-management`（管理界面 15672，AMQP 5672，
  `rabbitmq-diagnostics ping` 健康检查，数据卷持久化），账号密码通过环境变量注入；
- 生产者 `booking-service`：
  - 预约成功后发布 `BookingCreated` 事件（JSON 转换器 `JacksonJsonMessageConverter`）；
  - 开启发布确认（publisher confirm）与不可路由返回，失败时记录错误日志；
  - 发布异常不影响预约主流程（预约仍返回成功）；
- 消费者 `notification-service`（新增服务）：
  - 独立 MySQL 实例 `mysql-notification`（`notification_db`）；
  - `@RabbitListener` 消费 `gym.booking.notification.queue`，写入通知表；
  - 失败重试：3 次（500ms → 1s → 2s 退避），仍失败进入死信队列 `gym.booking.notification.dlq`；
  - 消费幂等：`notifications.event_id` 唯一约束 + 先查后写，重复消息只处理一次；
  - 消费日志记录“收到事件 / 已生成通知 / 重复事件忽略”。

### 2. 验证方法（实际运行命令与结果）

```bash
docker compose up -d --build
bash scripts/config-init.sh
bash scripts/message-test.sh
```

`message-test.sh` 实际输出（节选）：

```text
=== 0. 前置检查 ===
[OK] booking-service 就绪（等待 1s）：http://localhost:8083/actuator/health
[OK] notification-service 就绪（等待 1s）：http://localhost:8084/actuator/health
[OK] RabbitMQ 管理接口可用
[PASS] notification-service 已加载 Nacos 配置（队列=gym.booking.notification.queue）

=== 2. 预约课程：触发生产者发布 BookingCreated 事件 ===
[PASS] 预约成功 bookingId=30（booking-service 已发布领域事件）

=== 3. 等待消费者异步生成通知 ===
  [OK] 第 2s 观察到异步结果
[PASS] 消费者异步生成会员通知（bookingId=30）
[PASS] 通知记录已落库 notificationId=1

=== 5. RabbitMQ 队列可观察证据 ===
[PASS] 队列存在：gym.booking.notification.queue
  队列名: gym.booking.notification.queue
  消费者数: 1

通过: 13，失败: 0
MESSAGE TEST PASSED
```

### 3. 关键结论

- 预约接口只负责预约，通知由消费者异步完成：预约响应返回后约 2 秒通知才出现，验证了异步解耦；
- 重试 + 死信队列保证失败消息不会无限重入，也不会阻塞其他消息；
- 生产端确认机制 + 日志可在 Broker 异常时定位问题。

## 三、可观察证据（20%）

### 1. 完成结果

- **RabbitMQ 管理界面**：`gym.booking.notification.queue` / `gym.booking.notification.dlq`
  队列及消费者、消息数可查（截图见 screenshots）；
- **服务日志**：消费者 `收到预约领域事件 ...` → `已生成会员通知 ...`；
  失败用例出现 4 次消费尝试（1 次 + 3 次重试）并进入死信队列；
- **API 调用后异步结果变化**：预约接口返回后，`GET /api/notifications/member/{memberId}`
  从空变为包含 `bookingId` 的通知记录（异步生成）。

### 2. 验证方法（实际运行命令与结果）

```bash
# API 调用前：该会员没有通知
curl -s http://localhost:8084/api/notifications/member/8

# 触发预约（异步流程）
curl -s -X POST "http://localhost:8083/api/book?memberId=8&courseId=8"

# 约 2 秒后再查询：异步通知已生成
curl -s http://localhost:8084/api/notifications/member/8
```

实际通知内容：

```json
[{"notificationId":1,
  "eventId":"5b2a410d-8ecf-474a-85d5-8e01dcaf1b37",
  "bookingId":30,
  "memberId":8,
  "memberName":"async-member-1796519750",
  "courseId":8,
  "courseName":"异步消息验证课程-1796519750",
  "bookedCount":1,
  "status":"SENT",
  "message":"会员 async-member-1796519750 预约课程 异步消息验证课程-1796519750 成功（预约号 30，当前已约 1 人）",
  "createdAt":"2026-12-06T01:15:51.6..."}]
```

消费者日志（节选）：

```text
2026-12-06T01:15:51.242Z  INFO ... c.z.c.n.messaging.BookingEventConsumer : 收到预约领域事件 eventId=5b2a410d-... bookingId=30 memberId=8 courseName=异步消息验证课程-1796519750
2026-12-06T01:15:51.584Z  INFO ... c.z.c.n.service.NotificationService  : 已生成会员通知 notificationId=1 bookingId=30 memberId=8 message=会员 async-member-1796519750 预约课程 异步消息验证课程-1796519750 成功（预约号 30，当前已约 1 人）
2026-12-06T01:15:53.216Z  INFO ... c.z.c.n.messaging.BookingEventConsumer : 收到预约领域事件 eventId=6dd5c387-... bookingId=31 memberId=8 courseName=FAIL-异步重试演示-1796519750
...（共 4 次消费尝试：1 次 + 3 次重试，随后进入死信队列）
```

死信队列验证（`message-test.sh` 第 6 节）：

```text
[PASS] 重试耗尽后消息进入死信队列 gym.booking.notification.dlq（messages=1）
[PASS] 主队列已无积压消息（失败消息已死信，未无限重入队列）
[PASS] 消费失败的事件未生成通知（业务结果符合预期）
[PASS] 消费者日志记录了失败原因（模拟消费失败，共 2 条）
```

### 3. 关键结论

- 三类证据（管理界面队列、服务日志、API 异步结果）相互印证：消息确实经过 RabbitMQ
  由消费者处理，而不是在同一个请求里同步完成；
- 失败消息进入死信队列且有错误日志，可人工补偿。

## 四、测试（20%）

### 1. 完成结果

- 单元测试：
  - `booking-service`：`BookingEventPublisherTest`（事件字段、Broker 不可用时不抛异常）+ `BookingServiceTest`（成功发布、失败不发布），共 12 个测试通过；
  - `notification-service`：`NotificationServiceTest`（落库、幂等、非法事件、404）+ `BookingEventConsumerTest`（正常委托、失败前缀抛异常、关闭失败模拟），共 8 个测试通过；
- 端到端脚本 `scripts/message-test.sh`：触发一次完整发送与消费，并覆盖失败重试/死信、
  网关 JWT 查询、队列与日志可观察证据，共 13 项断言全部通过。

### 2. 验证方法（实际运行命令与结果）

```bash
# 单元测试
cd services/booking-service && ./mvnw -s settings.xml test
cd ../notification-service && ./mvnw -s settings.xml test

# 异步流程验收（可重复执行，脚本开始会清空队列）
bash scripts/message-test.sh
```

实际输出（节选）：

```text
# booking-service
[INFO] Tests run: 12, Failures: 0, Errors: 0, Skipped: 0
[INFO] BUILD SUCCESS

# notification-service
[INFO] Tests run: 8, Failures: 0, Errors: 0, Skipped: 0
[INFO] BUILD SUCCESS

# message-test.sh
通过: 13，失败: 0
MESSAGE TEST PASSED
```

### 3. 关键结论

- 脚本可重复执行（开始清空队列，使用唯一会员/课程名，结束时清理死信队列）；
- 断言覆盖「发送 → 消费 → 异步结果可见 → 失败重试 → 死信」完整链路。

## 五、截图清单

截图保存在 `docs/homework/week-11/screenshots/`，建议包含：

1. RabbitMQ 管理界面队列列表（`gym.booking.notification.queue` / `gym.booking.notification.dlq`）；
2. 主队列详情（消费者数 1、消息数、绑定信息）；
3. notification-service 消费日志（收到事件 + 已生成通知）；
4. 失败重试日志 + 死信队列中有 1 条消息；
5. `scripts/message-test.sh` 全部通过（13/13）终端输出；
6. 预约 API 与异步通知 API 的前后对比（可选）。

具体截图步骤见 `docs/homework/week-11/screenshots/README.md`。
