

本目录存放「配置管理」作业的验收截图（PNG/JPG）。
以下命令均在项目根目录（`/home/olthros/microservices-practice-2412190718`）执行。

## 准备：启动环境

```bash
# 1. 启动 Nacos 等组件 + 业务服务
docker compose up -d --build

# 2. 发布 Nacos 配置
bash scripts/config-init.sh
```

## 截图 1：Nacos 配置列表（配置中心接入）

1. 浏览器打开 http://localhost:18080/ ，使用账号 `nacos` 和 `.env` 中的
   `NACOS_PASSWORD` 登录；
2. 进入「配置管理 → 配置列表」，命名空间保持 `public`，Group 选择/搜索 `PERSONAL_GROUP`；
3. 应看到 8 个 Data ID（4 个服务 × dev/test）；
4. 截图保存为 `01-nacos-config-list.png`。

## 截图 2：Nacos 配置详情（所选非敏感配置）

1. 在配置列表中点击 `booking-service-dev.yaml` →「详情」；
2. 展示 `app.booking.enabled`、`app.booking.message`、`spring.cloud.openfeign...` 等内容；
3. 截图保存为 `02-nacos-config-detail.png`。

## 截图 3：服务实际读取到配置（配置中心接入）

终端执行（4 个服务各一条）：

```bash
curl -s http://localhost:8081/api/config      # user-service
curl -s http://localhost:8083/api/config      # booking-service
curl -s http://localhost:8080/api/config      # gateway-service
# course-service 端口随机，先执行：docker compose port --index=1 course-service 8082
```

确认返回值包含 `marker=nacos-<服务名>-dev` 与 `app.env=dev`；
截图保存为 `03-service-config-endpoints.png`。

## 截图 4：多环境切换（多环境配置）

```bash
# 列出 8 个 dev/test Data ID（token 用 scripts/config-init.sh 相同方式获取）
curl -s "http://localhost:8848/nacos/v3/admin/cs/config/list?accessToken=<token>&groupName=PERSONAL_GROUP&pageNo=1&pageSize=50"

# 切换 user-service 为 test 环境
APP_CONFIG_ENV=test docker compose up -d --no-deps user-service
sleep 20
curl -s http://localhost:8081/api/config
# 期望：app.env=test，marker=nacos-user-service-test，app.jwt.ttl-minutes=30

# 切回 dev
docker compose up -d --no-deps user-service
```

截图保存为 `04-multi-env-test.png`（同时保留 Nacos 配置列表页中 dev/test 两份配置的画面）。

## 截图 5：动态配置生效（动态配置验证）

```bash
# 1) 在 Nacos 控制台修改 booking-service-dev.yaml：
#    把 enabled: true 改为 enabled: false，并修改 message
# 2) 约 2 秒后验证（不需要重启/重新打包）
curl -s http://localhost:8083/api/config
#    期望：app.booking.enabled=false
curl -s -X POST 'http://localhost:8083/api/book?memberId=1&courseId=1'
#    期望：HTTP 503，message 包含「预约功能已关闭（Nacos 动态配置）」
# 3) 改回 enabled: true，再次预约应成功
```

也可直接运行完整验收脚本（推荐截图其输出）：

```bash
bash scripts/config-test.sh
# 期望：通过: 39，失败: 0 / CONFIG TEST PASSED
```

截图保存为：
- `05-dynamic-config-before-after.png`（修改前后 /api/config 与预约接口响应对比）；
- `06-config-test-passed.png`（config-test.sh 全部通过）。

## 截图 6：安全配置

```bash
# .env 已被忽略（无输出表示已忽略）
git check-ignore .env

# .env 未被 Git 跟踪（应报错/无输出）
git ls-files --error-unmatch .env

# .env.example 只有占位符
cat .env.example
```

截图保存为 `07-security-env-example.png`。


