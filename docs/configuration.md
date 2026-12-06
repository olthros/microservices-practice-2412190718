# Nacos 配置中心与多环境配置说明（week-10）

本文档说明微服务配置中心（Nacos Config）的接入方式、Data ID / Group 清单、
各环境配置内容、动态配置验证方法与安全约定。

## 1. 配置中心接入

- 依赖：`com.alibaba.cloud:spring-cloud-starter-alibaba-nacos-config`（版本由
  `spring-cloud-alibaba-dependencies` BOM 管理）。
- 导入方式：各服务 `src/main/resources/application.yml` 中通过 Spring Boot 标准
  `spring.config.import` 导入 Nacos 配置：

  ```yaml
  spring:
    config:
      import: optional:nacos:user-service-${APP_CONFIG_ENV:dev}.yaml?group=${CONFIG_GROUP:PERSONAL_GROUP}&refreshEnabled=true
    cloud:
      nacos:
        config:
          server-addr: ${NACOS_SERVER_ADDR:localhost:8848}
          username: ${NACOS_USERNAME:nacos}
          password: ${NACOS_PASSWORD:}
          group: ${CONFIG_GROUP:PERSONAL_GROUP}
          refresh-enabled: true
  ```

- 说明：
  - `optional:` 前缀保证 Nacos 不可用时服务仍能以本地兜底配置启动；
  - `${APP_CONFIG_ENV:dev}` 决定加载哪个环境的 Data ID（`dev` / `test`）；
  - `refreshEnabled=true` 打开运行期动态刷新；
  - 配置客户端连接 Nacos 的账号密码来自环境变量（`.env`），不写死在仓库中。

- 配置优先级（高 → 低）：**Nacos 导入配置 > 服务本地 application.yml > 代码默认值**。
  本地 `application.yml` 只保留启动必需的兜底项（数据源地址、JWT 密钥占位、端口等）。

## 2. Data ID 与 Group 清单

Nacos 地址：`http://localhost:8848`（控制台 `http://localhost:18080`）
Group：`PERSONAL_GROUP`

| Data ID | Group | 环境 | 使用服务 | 用途 |
| :--- | :--- | :--- | :--- | :--- |
| `user-service-dev.yaml` | PERSONAL_GROUP | dev | user-service | 本地开发：JWT 有效期 120 分钟、日志 INFO |
| `user-service-test.yaml` | PERSONAL_GROUP | test | user-service | 自动测试/演示：JWT 有效期 30 分钟、日志 DEBUG |
| `course-service-dev.yaml` | PERSONAL_GROUP | dev | course-service | 本地开发：Hikari 连接池 5、日志 INFO |
| `course-service-test.yaml` | PERSONAL_GROUP | test | course-service | 自动测试/演示：Hikari 连接池 3、日志 DEBUG |
| `booking-service-dev.yaml` | PERSONAL_GROUP | dev | booking-service | 本地开发：预约开关开启、Feign 超时 2s |
| `booking-service-test.yaml` | PERSONAL_GROUP | test | booking-service | 自动测试/演示：预约开关开启、Feign 超时 3s、DEBUG |
| `gateway-service-dev.yaml` | PERSONAL_GROUP | dev | gateway-service | 本地开发：JWT 签发方、网关日志 INFO |
| `gateway-service-test.yaml` | PERSONAL_GROUP | test | gateway-service | 自动测试/演示：网关日志 DEBUG |
| `notification-service-dev.yaml` | PERSONAL_GROUP | dev | notification-service | 本地开发：RabbitMQ 拓扑（Exchange/Queue/Routing Key/死信） |
| `notification-service-test.yaml` | PERSONAL_GROUP | test | notification-service | 自动测试/演示：消息拓扑、DEBUG 日志 |

规则：Data ID = `<服务名>-<环境>.yaml`，所有配置统一放在 `PERSONAL_GROUP`，
通过环境变量 `APP_CONFIG_ENV` 选择环境。配置示例源码保存在仓库 `config/nacos/` 目录，
由 `scripts/config-init.sh` 幂等发布到 Nacos。

## 3. 各 Data ID 的配置内容

### 3.1 所有服务公共项

| 配置项 | 说明 |
| :--- | :--- |
| `app.env` | 当前生效的环境标识（dev / test），用于验收确认读取了哪套配置 |
| `app.config.marker` | 配置来源标记（只存在于 Nacos，本地 yml 无此值；出现即证明配置来自配置中心） |
| `logging.level.com.zjgsu.czh.*` | 各服务日志级别，可在 Nacos 中集中调整 |

### 3.2 user-service（`user-service-dev.yaml` / `user-service-test.yaml`）

| 配置项 | dev | test | 说明 |
| :--- | :--- | :--- | :--- |
| `app.jwt.ttl-minutes` | 120 | 30 | JWT 过期时间（登录响应 `expiresIn` 秒数）；支持动态刷新 |
| `logging.level.com.zjgsu.czh.userservice` | INFO | DEBUG | 日志级别 |

### 3.3 course-service（`course-service-dev.yaml` / `course-service-test.yaml`）

| 配置项 | dev | test | 说明 |
| :--- | :--- | :--- | :--- |
| `spring.datasource.hikari.maximum-pool-size` | 5 | 3 | 数据库连接池参数 |
| `logging.level.com.zjgsu.czh.courseservice` | INFO | DEBUG | 日志级别 |

### 3.4 booking-service（`booking-service-dev.yaml` / `booking-service-test.yaml`）

| 配置项 | dev | test | 说明 |
| :--- | :--- | :--- | :--- |
| `app.booking.enabled` | true | true | 预约业务开关，**支持动态刷新**（关闭后预约接口返回 503） |
| `app.booking.message` | 预约功能已开启（Nacos 动态配置） | 预约功能已开启（Nacos test 配置） | 开关提示语，随开关一起动态展示 |
| `spring.cloud.openfeign.client.config.default.connect-timeout` | 2000 | 3000 | Feign 连接超时（毫秒） |
| `spring.cloud.openfeign.client.config.default.read-timeout` | 2000 | 3000 | Feign 读取超时（毫秒） |
| `logging.level.com.zjgsu.czh.bookingservice` | INFO | DEBUG | 日志级别 |

### 3.5 gateway-service（`gateway-service-dev.yaml` / `gateway-service-test.yaml`）

| 配置项 | dev | test | 说明 |
| :--- | :--- | :--- | :--- |
| `app.jwt.issuer` | user-service | user-service | JWT 签发方校验 |
| `logging.level.org.springframework.cloud.gateway` | INFO | DEBUG | 网关日志级别 |

### 3.6 notification-service（`notification-service-dev.yaml` / `notification-service-test.yaml`）

| 配置项 | dev | test | 说明 |
| :--- | :--- | :--- | :--- |
| `app.messaging.exchange` | gym.booking.events | 同左 | 预约事件 Topic Exchange |
| `app.messaging.queue` | gym.booking.notification.queue | 同左 | 通知消费队列（绑定 routing key） |
| `app.messaging.routing-key` | gym.booking.created | 同左 | 预约成功事件 routing key |
| `app.messaging.dead-letter-exchange` / `dead-letter-queue` | gym.booking.events.dlx / gym.booking.notification.dlq | 同左 | 死信交换机与死信队列 |
| `app.messaging.fail-on-course-prefix` | FAIL- | FAIL- | 失败重试演示开关（课程名以此开头时消费者故意失败） |
| `logging.level.com.zjgsu.czh.notificationservice` | INFO | DEBUG | 日志级别 |

## 4. 多环境切换

1. 环境由环境变量 `APP_CONFIG_ENV` 决定（默认 `dev`）：

   ```bash
   # 全部服务使用 dev 配置（默认）
   docker compose up -d --build

   # 只把 user-service 切到 test 环境（演示/测试用）
   APP_CONFIG_ENV=test docker compose up -d --no-deps user-service
   ```

2. `compose.yaml` 为 4 个业务服务统一注入：

   ```yaml
   - APP_CONFIG_ENV=${APP_CONFIG_ENV:-dev}
   - CONFIG_GROUP=${CONFIG_GROUP:-PERSONAL_GROUP}
   ```

3. 环境差异用于验证隔离效果：
   - user-service 切到 test 后：`/api/config` 返回 `app.env=test`、`marker=nacos-user-service-test`、
     `ttl-minutes=30`，登录响应 `expiresIn=1800`（30 分钟）；
   - 切回 dev 后恢复 `app.env=dev`、`ttl-minutes=120`、`expiresIn=7200`。

## 5. 动态配置验证

- 打开动态刷新的配置被修改后，Nacos 会通知服务端，Spring Cloud 重新绑定
  `@ConfigurationProperties` Bean（本项目的 `*ServiceConfigProperties`），
  无需重启、无需重新打包即可生效。
- 可动态观察的配置：
  - `user-service`：`app.jwt.ttl-minutes` —— 修改后立即影响新签发 JWT 的 `expiresIn`；
  - `booking-service`：`app.booking.enabled` + `app.booking.message` —— 修改后预约接口
    立即返回 503「预约功能已关闭（Nacos 动态配置）」。
- 验收命令：

  ```bash
  bash scripts/config-test.sh
  ```

  脚本会通过 Nacos OpenAPI（v3 admin）修改配置，再轮询各服务 `/api/config` 验证生效，
  最后自动恢复基线配置。

## 6. 验收端点 `/api/config`

5 个服务都提供只读验收端点（网关的 `/api/config` 为公开路径），返回服务当前**实际生效**的配置：

```json
{
  "service": "booking-service",
  "dataId": "booking-service-dev.yaml",
  "group": "PERSONAL_GROUP",
  "values": {
    "app.env": "dev",
    "app.config.marker": "nacos-booking-service-dev",
    "app.booking.enabled": true,
    "app.booking.message": "预约功能已开启（Nacos 动态配置）",
    "app.feign.connect-timeout": 2000,
    "app.feign.read-timeout": 2000,
    "spring.cloud.openfeign.client.config.default.read-timeout": "2000",
    "logging.level.com.zjgsu.czh.bookingservice": "INFO"
  }
}
```

- 直接访问：`http://localhost:8081/api/config`、`http://localhost:8083/api/config`、
  网关 `http://localhost:8080/api/config`；course-service 端口随机映射，可用
  `docker compose port --index=1 course-service 8082` 查询。

## 7. 安全配置约定

- 不提交真实密码与密钥：
  - `.env` 已被 `.gitignore` 忽略，不进入 Git；
  - 仓库只提交 `.env.example`（占位符），README 说明本地如何设置环境变量；
  - Nacos 中只存放非敏感配置（业务开关、超时、日志级别、连接池大小、JWT 过期时间），
    **不存放**数据库密码、JWT 签名密钥、Nacos 密码；
  - Nacos 鉴权开启（`NACOS_AUTH_ENABLE=true`），控制台密码通过 `.env` 注入；
- 敏感信息注入链路：
  - 数据库密码：`compose.yaml` 环境变量 / 服务本地 yml 中为开发默认值；
  - JWT 密钥：`JWT_SECRET` 环境变量 → user-service / gateway-service；
  - Nacos 账号密码：`NACOS_PASSWORD` 环境变量 → 各服务配置客户端。

## 8. 脚本

| 脚本 | 作用 |
| :--- | :--- |
| `scripts/config-init.sh` | 把 `config/nacos/*.yaml` 幂等发布到 Nacos（group=PERSONAL_GROUP） |
| `scripts/config-test.sh` | 配置中心接入 / 多环境 / 动态刷新 / 安全约定 四方面自动验收 |
