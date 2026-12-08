# 健身房会员管理系统

课程：微服务开发与实践<br>
姓名：程子恒<br>
学号：2412190718<br>
仓库用途：作业提交

## 项目简介

本项目是一个基于微服务架构的健身房会员管理系统，为传统健身房提供数字化运营方案，打通会员、教练和管理员之间的信息壁垒。

业务背景：传统健身房在会员管理、排课预约、签到消课等环节依赖人工记录，容易出现信息差错、体验不佳等问题。本项目通过微服务拆分解决这一痛点。

目标用户：

- 管理员：管理健身房日常运营、会员卡种、教练排班和财务数据。
- 教练：查看排班表、查看预约名单、核销会员签到。
- 会员：注册登录、购买会员卡或课包、在线预约、查看历史记录。

## 用户角色与权限

| 角色 | 权限 |
| :--- | :--- |
| 游客 | 只能访问登录接口和健康检查接口 |
| MEMBER | 登录、查看会员信息、预约课程、查看课程 |
| ADMIN | 会员的全部权限，并可访问 /api/admin/** 管理接口 |

演示账号：

| 用户名 | 密码 | 角色 |
| :--- | :--- | :--- |
| admin | root | ADMIN |
| member | root | MEMBER |

密码使用 BCrypt 哈希保存，数据库中只保存哈希。

## 技术栈

- Java 25
- Spring Boot 4.1.x
- Spring Cloud 2025.1.x
- Spring Cloud Alibaba 2025.1.x
- Spring Cloud Gateway Server WebFlux
- Spring Security + JWT HS256
- Spring Data JPA + MySQL 8.4
- Nacos 3.2（服务注册发现）+ Nacos Config（集中配置、多环境、动态刷新）
- RabbitMQ 4.3（异步消息、领域事件、死信队列）
- OpenFeign + LoadBalancer
- Docker Compose

## 仓库结构

```text
.
├── compose.yaml
├── .env.example
├── README.md
├── config/
│   └── nacos/                # Nacos 配置示例（dev/test 两套 Data ID）
├── docs/
│   ├── project-proposal.md
│   ├── database.md
│   ├── configuration.md      # 配置中心与多环境配置说明
│   ├── messaging.md          # 异步消息 / 领域事件设计
│   ├── microservices-design.md
│   ├── service-communication.md
│   ├── security.md
│   └── homework/week-01 ... week-12
├── scripts/
│   ├── smoke-test.sh
│   ├── e2e-test.sh
│   ├── auth-test.sh
│   ├── config-init.sh        # 发布 Nacos 配置
│   ├── config-test.sh        # 配置管理验收
│   ├── message-test.sh       # RabbitMQ 异步消息验收
│   └── scaling-test.sh       # 应用扩容验证（course-service 实例扩缩容）
├── monolith/
└── services/
    ├── gateway-service/
    ├── user-service/
    ├── course-service/
    ├── booking-service/
    └── notification-service/
```

## 架构

```mermaid
graph TD
    Client[客户端] -->|8080| Gateway[gateway-service]
    Gateway -->|/api/auth/** /api/members/** /api/admin/**| User[user-service:8081]
    Gateway -->|/api/courses/**| Course[course-service:8082 ×1~2]
    Gateway -->|/api/book/**| Booking[booking-service:8083]
    Gateway -->|/api/notifications/**| Notify[notification-service:8084]
    Booking -->|OpenFeign| User
    Booking -->|OpenFeign| Course
    Booking -->|publish BookingCreated| MQ[[RabbitMQ 4.3: gym.booking.events]]
    MQ -->|gym.booking.created| Notify
    User --> UserDB[(mysql-user: user_db)]
    Course --> CourseDB[(mysql-course: course_db)]
    Booking --> BookingDB[(mysql-booking: booking_db)]
    Notify --> NotifyDB[(mysql-notification: notification_db)]
```

外部请求统一从网关进入。网关校验 JWT 后按路径转发，下游服务不信任客户端传来的身份请求头。

## 数据库拆分

三个业务服务各自拥有独立的 MySQL 实例（数据库级与实例级双重隔离），互不共享连接与存储：

| 容器 | 数据库 | 数据卷 | 使用方 |
| :--- | :--- | :--- | :--- |
| mysql-user | user_db | mysql_user_data | user-service（会员、账号） |
| mysql-course | course_db | mysql_course_data | course-service（课程、名额） |
| mysql-booking | booking_db | mysql_booking_data | booking-service（预约记录） |
| mysql-notification | notification_db | mysql_notification_data | notification-service（会员通知） |

- 每个实例通过 `MYSQL_DATABASE` 环境变量在首次初始化时创建自己的数据库。
- 各服务通过 `DB_HOST` 指向自己的实例，JPA `ddl-auto: update` 自动建表。
- `course-service` 扩容到多个实例时，所有实例都连接同一个 `mysql-course`，保证扩缩容前后业务数据一致。
- booking-service 每次预约成功后，向 `booking_db.bookings` 表写入一条预约记录（会员、课程、预约成功时的已约人数、时间等快照）。

## 配置中心（Nacos Config）

5 个服务（含 notification-service）的非敏感配置（业务开关、JWT 过期时间、Feign 超时、
RabbitMQ 拓扑、日志级别、连接池参数等）已迁移到 Nacos 集中管理，本地 `application.yml` 只保留启动兜底项。支持 dev / test 两套环境，
通过环境变量 `APP_CONFIG_ENV` 切换；配置修改后动态刷新（无需重启、无需重新打包）。

| 配置项 | 说明 |
| :--- | :--- |
| Data ID 规则 | `<服务名>-<环境>.yaml`（如 `booking-service-dev.yaml`） |
| Group | `PERSONAL_GROUP` |
| 环境 | `dev`（本地开发）/ `test`（自动测试、演示） |
| 配置源码 | 仓库 `config/nacos/` 目录 |
| 生效方式 | `spring.config.import: optional:nacos:...&refreshEnabled=true` |
| 验收端点 | 各服务 `GET /api/config`（网关为公开路径） |

首次启动或修改 `config/nacos/` 后，发布配置到 Nacos：

```bash
bash scripts/config-init.sh
```

查看服务实际生效的配置：

```bash
curl -s http://localhost:8081/api/config    # user-service
curl -s http://localhost:8083/api/config    # booking-service
curl -s http://localhost:8080/api/config    # gateway-service
```

多环境切换示例（把 user-service 切到 test 环境）：

```bash
APP_CONFIG_ENV=test docker compose up -d --no-deps user-service
```

动态配置示例：在 Nacos 控制台修改 `booking-service-dev.yaml` 的 `app.booking.enabled: false`
后，无需重启，预约接口立即返回 503；改回 `true` 立即恢复。

完整 Data ID 清单、各配置项含义与验证方法见 [docs/configuration.md](docs/configuration.md)，
作业记录见 [docs/homework/week-10/index.md](docs/homework/week-10/index.md)。

## 异步消息（RabbitMQ）

预约成功后，booking-service 发布 `BookingCreated` 领域事件，notification-service
异步消费并生成会员通知，实现「预约主流程」与「通知业务」解耦：

| 元素 | 说明 |
| :--- | :--- |
| 事件 | `BookingCreated`（eventId / bookingId / memberId / courseId / bookedCount 等快照） |
| 生产者 | booking-service → Topic Exchange `gym.booking.events`，routing key `gym.booking.created` |
| 消费者 | notification-service ← 队列 `gym.booking.notification.queue`，写入 `notification_db.notifications` |
| 失败处理 | 消费重试 3 次（退避），仍失败进入死信队列 `gym.booking.notification.dlq`；生产端发布确认 + 错误日志 |
| 幂等 | `notifications.event_id` 唯一约束 + 先查后写，重复消息只生成一条通知 |

完整消息 JSON 示例、拓扑与可靠性设计见 [docs/messaging.md](docs/messaging.md)。

验证（触发一次完整发送与消费，含失败重试/死信验证）：

```bash
bash scripts/message-test.sh
```

- RabbitMQ 管理界面：<http://localhost:15672/>（账号见 `.env` 的 `RABBITMQ_USER` / `RABBITMQ_PASSWORD`）
- 通知查询：`GET http://localhost:8084/api/notifications/member/{memberId}`

## 应用扩容

课程服务 `course-service` 支持用 Docker Compose 在 1 个和 2 个实例之间扩缩容，用于验证
网关转发、实例共享数据库、停止实例与缩容后的可用性：

| 项目 | 说明 |
| :--- | :--- |
| 扩容对象 | `course-service`（容器 `mysql-course` / `course_db` / `courses` 表） |
| 请求入口 | `gateway-service:8080` → `/api/courses/**` → Nacos 注册发现 `lb://course-service` |
| 多实例支持 | 无固定 `container_name`；宿主机端口 `127.0.0.1::8082` 随机映射；两个实例共享 `mysql-course` |
| 实例识别 | 读接口 `GET /api/courses/{id}/check` 响应中的 `instanceId`（实例 hostname:8082） |

```bash
# 扩容到 2 个实例 / 缩容到 1 个实例
docker compose up -d --scale course-service=2
docker compose up -d --scale course-service=1

# 自动验证：基线建记录 -> 双实例读取 -> 停原实例 -> 恢复缩容 -> 数据核对
bash scripts/scaling-test.sh
```

扩容方案、验证结果与复盘说明见 [docs/homework/week-12/index.md](docs/homework/week-12/index.md)，
截图见 `docs/homework/week-12/screenshots/`。

## 网关路由

| 路径 | 目标服务 | 认证要求 |
| :--- | :--- | :--- |
| /api/auth/login | user-service | 公开 |
| /api/auth/me | user-service | 需要 JWT |
| /api/members/** | user-service | 需要 JWT |
| /api/admin/** | user-service | 需要 ADMIN |
| /api/courses/** | course-service | 需要 JWT |
| /api/book/** | booking-service | 需要 JWT |
| /api/notifications/** | notification-service | 需要 JWT |
| /api/health | gateway-service | 公开 |

## 快速开始

环境要求：JDK 25、Maven 3.9+、Docker Desktop。

复制环境变量模板：

```bash
cp .env.example .env
```

确认 .env 中的 NACOS_PASSWORD 和 JWT_SECRET。JWT_SECRET 至少 32 字节，user-service 与 gateway-service 必须一致。

首次启动 Nacos 3.x 需要初始化管理员密码：

1. 打开 http://localhost:18080/
2. 设置 nacos 用户密码
3. 将密码写入 .env 的 NACOS_PASSWORD

构建并启动：

```bash
docker compose up -d --build
docker compose ps
```

发布 Nacos 配置（首次启动或修改 `config/nacos/` 后执行，幂等）：

```bash
bash scripts/config-init.sh
```

健康检查：

- 网关：http://localhost:8080/api/health
- Actuator：http://localhost:8080/actuator/health
- Nacos：http://localhost:18080/
- RabbitMQ 管理界面：http://localhost:15672/（账号见 .env 的 RABBITMQ_USER / RABBITMQ_PASSWORD）

## 登录与接口示例

登录：

```bash
curl -s -X POST http://localhost:8080/api/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"username":"admin","password":"root"}'
```

响应：

```json
{
  "accessToken": "eyJhbGciOiJIUzI1NiJ9....",
  "tokenType": "Bearer",
  "expiresIn": 7200,
  "username": "admin",
  "role": "ADMIN"
}
```

访问管理接口：

```bash
curl -i -H "Authorization: Bearer <accessToken>" \
  http://localhost:8080/api/admin/members
```

预约课程（成功后返回 bookingId，并在 booking_db 写入预约记录）：

```bash
curl -X POST "http://localhost:8080/api/book?memberId=1&courseId=1" \
  -H "Authorization: Bearer <accessToken>"
```

查询单条预约记录：

```bash
curl -H "Authorization: Bearer <accessToken>" \
  http://localhost:8080/api/book/1
```

查询某个会员的全部预约记录（按时间倒序）：

```bash
curl -H "Authorization: Bearer <accessToken>" \
  http://localhost:8080/api/book/member/1
```

查询异步生成的会员通知（预约成功后 1~2 秒由 notification-service 写入）：

```bash
curl -H "Authorization: Bearer <accessToken>" \
  http://localhost:8080/api/notifications/member/1
```

## 测试

各服务测试不依赖真实 Nacos 和 MySQL：

```bash
cd services/user-service
./mvnw -s settings.xml test

cd ../gateway-service
./mvnw -s settings.xml test

cd ../course-service
./mvnw -s settings.xml test

cd ../booking-service
./mvnw -s settings.xml test

cd ../notification-service
./mvnw -s settings.xml test
```

认证与网关验收：

```bash
bash scripts/auth-test.sh
```

冒烟检查：

```bash
bash scripts/smoke-test.sh
```

跨服务预约与负载均衡：

```bash
docker compose up -d --build --scale course-service=2
bash scripts/e2e-test.sh
```

配置管理验收（配置中心接入 / 多环境 / 动态刷新 / 安全约定）：

```bash
bash scripts/config-init.sh
bash scripts/config-test.sh
```

异步消息验收（预约 → 发送事件 → 消费通知，含失败重试与死信队列）：

```bash
bash scripts/message-test.sh
```

应用扩容验收（1 实例 → 2 实例 → 停止原实例 → 恢复缩容，网关核对业务数据）：

```bash
bash scripts/scaling-test.sh
```

## 每周文档

- week-01 需求与选题
- week-02 Spring Boot 起步
- week-03 单体应用与数据库持久化
- week-04 业务规则与测试
- week-05 Docker 容器化
- week-06 微服务拆分
- week-07 服务注册与发现
- week-08 服务通信与负载均衡
- week-09 API Gateway、JWT 认证与网关鉴权
- week-10 配置管理（Nacos Config、多环境、动态刷新）
- week-11 异步消息（RabbitMQ、领域事件、死信队列）
- week-12 应用扩容与验证（多实例、共享数据库、扩缩容验证）

## 安全说明

- 密码使用 BCrypt 哈希存储，不保存明文。
- JWT 使用 HS256，密钥通过环境变量注入。
- 网关删除客户端伪造的 X-User-* 请求头，只写入验签后的身份信息。
- 管理接口在网关和 user-service 两层校验 ADMIN 角色。
- Nacos 只存放非敏感配置，数据库密码、JWT 密钥、Nacos 密码等敏感信息一律通过环境变量注入。
- `.env` 已被 `.gitignore` 忽略，仓库只提交 `.env.example`（占位符模板）；
  本地运行前复制为 `.env` 并填写 `NACOS_PASSWORD`、`JWT_SECRET` 等变量。
- Nacos 开启鉴权（`NACOS_AUTH_ENABLE=true`），各服务配置客户端通过环境变量注入账号密码。
- RabbitMQ 账号密码通过环境变量注入（`RABBITMQ_USER` / `RABBITMQ_PASSWORD`，见 `.env`），
  仓库只提交占位符；RabbitMQ 管理界面对外暴露仅用于本地开发。
- 生产部署只应暴露 gateway-service 的 8080 端口，8081、8082、8083 仅用于本地调试。
