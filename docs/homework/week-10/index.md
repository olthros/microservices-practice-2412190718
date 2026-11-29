# 第十次作业：配置管理（Nacos Config）

本作业在原有微服务项目（gateway / user / course / booking + 三个 MySQL 实例）基础上，
接入 Nacos 配置中心，完成多环境配置、动态配置刷新与安全配置约定。

## 一、配置中心（30%）

### 1. 完成结果

- 4 个服务（gateway-service、user-service、course-service、booking-service）全部接入
  `spring-cloud-starter-alibaba-nacos-config`，配置在 Nacos 中集中管理。
- 通过 Spring Boot 标准 `spring.config.import` 导入 Nacos 配置，本地 `application.yml`
  只保留启动兜底项（数据源地址、端口、JWT 密钥占位等）。
- 迁移到 Nacos 的非敏感配置包括：
  - 数据库连接池参数（course-service：`spring.datasource.hikari.maximum-pool-size`）；
  - JWT 过期时间（user-service：`app.jwt.ttl-minutes`）与签发方（gateway/user-service）；
  - Feign 超时配置（booking-service：`spring.cloud.openfeign.client.config.default.*`）；
  - 日志级别（各服务 `logging.level.*`）；
  - 业务开关与业务参数（booking-service：`app.booking.enabled` / `app.booking.message`）。
- 为验收新增只读端点 `GET /api/config`，返回服务**当前实际生效**的配置值
  （包含只在 Nacos 中存在的 `app.config.marker` 标记）。

### 2. Data ID / Group 清单

Group 统一为 `PERSONAL_GROUP`，Data ID 规则为 `<服务名>-<环境>.yaml`：

| Data ID | 环境 | 使用服务 |
| :--- | :--- | :--- |
| `user-service-dev.yaml` / `user-service-test.yaml` | dev / test | user-service |
| `course-service-dev.yaml` / `course-service-test.yaml` | dev / test | course-service |
| `booking-service-dev.yaml` / `booking-service-test.yaml` | dev / test | booking-service |
| `gateway-service-dev.yaml` / `gateway-service-test.yaml` | dev / test | gateway-service |

完整说明见 `docs/configuration.md`。

### 3. 验证方法（实际运行命令与结果）

```bash
# 1) 发布仓库中的配置示例到 Nacos（幂等）
bash scripts/config-init.sh

# 2) 启动服务
docker compose up -d --build

# 3) 直接查看各服务实际生效的配置
curl -s http://localhost:8081/api/config
curl -s http://localhost:8083/api/config
curl -s http://localhost:8080/api/config
```

实际输出（节选）：

```json
// user-service
{"service":"user-service","dataId":"user-service-dev.yaml","group":"PERSONAL_GROUP",
 "values":{"app.env":"dev","app.config.marker":"nacos-user-service-dev",
           "app.jwt.ttl-minutes":120,"app.jwt.issuer":"user-service",
           "logging.level.com.zjgsu.czh.userservice":"INFO"}}

// booking-service
{"service":"booking-service","dataId":"booking-service-dev.yaml","group":"PERSONAL_GROUP",
 "values":{"app.env":"dev","app.config.marker":"nacos-booking-service-dev",
           "app.booking.enabled":true,"app.booking.message":"预约功能已开启（Nacos 动态配置）",
           "app.feign.connect-timeout":2000,"app.feign.read-timeout":2000,
           "logging.level.com.zjgsu.czh.bookingservice":"INFO"}}
```

`app.config.marker` 只存在于 Nacos 配置中（本地 yml 无此值），4 个服务都能返回
`nacos-<服务名>-dev`，说明配置确实从配置中心读取，而不是本地默认值。

`scripts/config-test.sh` 自动化验收输出（节选）：

```text
=== 1. 配置中心接入：多服务集中管理 ===
  user-service: dataId=user-service-dev.yaml group=PERSONAL_GROUP app.env=dev marker=nacos-user-service-dev
[PASS] user-service 从 Nacos 读取 dev 配置（marker=nacos-user-service-dev）
  course-service: dataId=course-service-dev.yaml group=PERSONAL_GROUP app.env=dev marker=nacos-course-service-dev
[PASS] course-service 从 Nacos 读取 dev 配置（marker=nacos-course-service-dev）
  booking-service: dataId=booking-service-dev.yaml group=PERSONAL_GROUP app.env=dev marker=nacos-booking-service-dev
[PASS] booking-service 从 Nacos 读取 dev 配置（marker=nacos-booking-service-dev）
  gateway-service: dataId=gateway-service-dev.yaml group=PERSONAL_GROUP app.env=dev marker=nacos-gateway-service-dev
[PASS] gateway-service 从 Nacos 读取 dev 配置（marker=nacos-gateway-service-dev）
[PASS] Nacos 中存在 user-service-dev.yaml（group=PERSONAL_GROUP）
[PASS] Nacos 中存在 course-service-dev.yaml（group=PERSONAL_GROUP）
[PASS] Nacos 中存在 booking-service-dev.yaml（group=PERSONAL_GROUP）
[PASS] Nacos 中存在 gateway-service-dev.yaml（group=PERSONAL_GROUP）
```

截图见 `docs/homework/week-10/screenshots/`。

## 二、多环境配置（20%）

### 1. 完成结果

- 为 4 个服务分别创建 **dev（本地开发）** 与 **test（自动测试/演示）** 两套 Data ID，
  共 8 份配置，全部位于 `PERSONAL_GROUP`。
- 环境通过环境变量 `APP_CONFIG_ENV`（默认 `dev`）选择；`compose.yaml` 为所有业务服务注入
  `APP_CONFIG_ENV` 与 `CONFIG_GROUP`。
- dev / test 差异示例：
  - user-service：`app.jwt.ttl-minutes` 120（dev） vs 30（test），日志 INFO vs DEBUG；
  - course-service：Hikari 连接池 5（dev） vs 3（test）；
  - booking-service / gateway-service：Feign 超时、日志级别不同；
  - `app.env` 与 `app.config.marker` 标记当前环境，便于验收。

### 2. 验证方法（实际运行命令与结果）

```bash
# 列出 Nacos 中 PERSONAL_GROUP 下的配置（8 份）
curl -s "http://localhost:8848/nacos/v3/admin/cs/config/list?accessToken=<token>&groupName=PERSONAL_GROUP&pageNo=1&pageSize=50"

# 只把 user-service 切换到 test 环境
APP_CONFIG_ENV=test docker compose up -d --no-deps user-service

# 查看切换结果
curl -s http://localhost:8081/api/config
curl -s -X POST http://localhost:8080/api/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"username":"member","password":"root"}'

# 切回 dev
docker compose up -d --no-deps user-service
```

实际输出（节选，来自 `scripts/config-test.sh`）：

```text
=== 2. 多环境配置：dev / test 两套 Data ID ===
[PASS] 多环境配置存在：user-service-dev.yaml
[PASS] 多环境配置存在：user-service-test.yaml
[PASS] 多环境配置存在：course-service-dev.yaml
[PASS] 多环境配置存在：course-service-test.yaml
[PASS] 多环境配置存在：booking-service-dev.yaml
[PASS] 多环境配置存在：booking-service-test.yaml
[PASS] 多环境配置存在：gateway-service-dev.yaml
[PASS] 多环境配置存在：gateway-service-test.yaml

  -- 使用 APP_CONFIG_ENV=test 重启 user-service，验证环境切换 --
  [OK] user-service 已按 test 环境重建，等待启动...
  [OK] user-service(test) app.env=test（等待 7s）
  [OK] user-service(test) app.config.marker=nacos-user-service-test（等待 1s）
  [OK] user-service(test) app.jwt.ttl-minutes=30（等待 1s）
[PASS] test 环境生效：app.env=test, marker=nacos-user-service-test, ttl-minutes=30
[PASS] test 环境 JWT 有效期 30 分钟（expiresIn=1800）
  -- 恢复 user-service 为 dev 环境 --
  [OK] user-service(dev) app.env=dev（等待 7s）
[PASS] user-service 已恢复 dev 环境
```

### 3. 关键结论

- 同一份代码通过 `APP_CONFIG_ENV` 切换 Data ID 即可切换环境，无需改动代码或重新打包；
- test 环境 JWT 有效期 30 分钟（登录响应 `expiresIn=1800`），dev 为 120 分钟（7200），
  说明环境边界清晰、配置确实生效。

## 三、动态配置验证（20%）

### 1. 完成结果

- 导入配置时使用 `refreshEnabled=true`，Nacos 配置变更后 Spring Cloud 重新绑定
  `@ConfigurationProperties` Bean（`*ServiceConfigProperties`），服务无需重启、无需重新打包。
- 选择两个可动态观察的配置：
  1. **user-service `app.jwt.ttl-minutes`**：修改后新签发 JWT 的过期时间立即变化；
  2. **booking-service `app.booking.enabled` / `app.booking.message`**：预约业务开关，
     关闭后预约接口立即返回 503（提示语同样来自 Nacos 配置），失败请求不写入预约记录。

### 2. 验证方法（实际运行命令与结果）

`scripts/config-test.sh` 通过 Nacos v3 OpenAPI 发布新配置，再轮询 `/api/config` 验证生效：

```text
=== 3. 动态配置验证：修改 Nacos 配置无需重启即生效 ===
  -- 3.1 JWT 有效期动态调整（120 分钟 -> 90 分钟） --
[PASS] 已向 Nacos 发布 user-service-dev.yaml（ttl-minutes=90），未重启 user-service
  [OK] user-service(动态) app.jwt.ttl-minutes=90（等待 2s）
[PASS] user-service 端点立即读到新配置 ttl-minutes=90
[PASS] 新签发 JWT 有效期变为 90 分钟（expiresIn=5400，无需重新打包）
  [OK] user-service(恢复) app.jwt.ttl-minutes=120（等待 2s）
[PASS] 已恢复 ttl-minutes=120

  -- 3.2 预约业务开关动态关闭 / 开启 --
  [OK] booking-service app.booking.enabled=true（等待 1s）
[PASS] 预约开关基线为 true
  测试数据：memberId=3 courseId=3
[PASS] 开关开启时预约成功（bookingId=13）
[PASS] 已向 Nacos 发布 booking-service-dev.yaml（app.booking.enabled=false），未重启 booking-service
  [OK] booking-service(动态) app.booking.enabled=false（等待 2s）
[PASS] booking-service 端点立即读到 app.booking.enabled=false
[PASS] 开关关闭后预约被拒绝（HTTP 503，提示来自 Nacos 配置）
[PASS] 关闭期间失败请求未写入预约记录（bookings 行数仍为 13）
  [OK] booking-service(恢复) app.booking.enabled=true（等待 2s）
[PASS] 恢复开关后预约再次成功（bookingId=14，服务未重启）
```

### 3. 关键结论

- 修改 Nacos 配置后约 2 秒即生效，整个过程没有重启容器、没有重新打包；
- 动态开关关闭时即使调用预约接口也不会产生预约记录，业务被可靠拦截；
- 恢复配置后预约业务立即恢复正常。

## 四、安全配置（15%）

### 1. 完成结果

- `.env` 已加入 `.gitignore`，未提交到 Git；仓库只提交 `.env.example`（占位符模板）。
- Nacos 中只存放非敏感配置（业务开关、超时、日志级别、连接池、JWT 过期时间），
  不存放数据库密码、JWT 签名密钥、Nacos 控制台密码。
- Nacos 开启鉴权（`NACOS_AUTH_ENABLE=true`），各服务配置客户端通过环境变量
  `NACOS_USERNAME` / `NACOS_PASSWORD` 注入凭据；JWT 密钥通过 `JWT_SECRET` 环境变量注入。
- README 中说明本地如何设置环境变量（复制 `.env.example` 为 `.env` 并填写）。

### 2. 验证方法（实际运行命令与结果）

```text
=== 4. 安全配置：不提交密码与密钥 ===
[PASS] .env 已被 .gitignore 忽略，不会提交到 Git
[PASS] .env 未被 Git 跟踪
[PASS] 存在 .env.example 环境变量模板
[PASS] .env.example 中不含真实密码/密钥（仅占位符）
[PASS] config/nacos 中的 Nacos 配置不含密码/密钥字段
```

### 3. 关键结论

- 代码仓库、Nacos 配置、文档中均无真实密码/密钥；
- 本地运行只需按 `.env.example` 填写 `NACOS_PASSWORD`、`JWT_SECRET` 等环境变量即可复现。

## 五、验收汇总

```bash
bash scripts/config-test.sh
# 通过: 39，失败: 0
# CONFIG TEST PASSED

# 回归验证（原有功能）
bash scripts/smoke-test.sh     # 全部通过
bash scripts/auth-test.sh      # 15/15 通过
bash scripts/e2e-test.sh       # 跨服务预约 + 负载均衡 + 依赖故障恢复 通过
# 单元测试
cd services/user-service && ./mvnw -s settings.xml test     # 通过
cd ../course-service && ./mvnw -s settings.xml test          # 通过
cd ../booking-service && ./mvnw -s settings.xml test         # 通过
cd ../gateway-service && ./mvnw -s settings.xml test         # 通过
```

## 六、截图清单

截图保存在 `docs/homework/week-10/screenshots/`，建议包含：

1. Nacos 控制台 `配置管理 → 配置列表`（group=PERSONAL_GROUP，8 个 Data ID）；
2. `booking-service-dev.yaml` 等配置详情（展示非敏感配置内容）；
3. 4 个服务 `/api/config` 返回值（证明读取到 Nacos 配置）；
4. 多环境切换（`APP_CONFIG_ENV=test` 后 app.env=test、ttl=30）；
5. 动态配置修改前后对比（预约开关关闭时预约接口 503）与 `config-test.sh` 全部通过（39/39）；
6. `.env.example` 与 `git check-ignore .env` 输出（安全配置）。

具体截图步骤见 `docs/homework/week-10/screenshots/README.md`。
