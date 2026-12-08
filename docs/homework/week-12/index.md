# 第十二次作业：应用扩容与验证

本周选择课程服务 `course-service` 作为扩容对象，用 Docker Compose 将它从 1 个实例扩容到 2 个实例，
验证网关转发、实例共享业务数据，以及停止原实例、缩容后业务仍然可用。

## 一、扩容方案

### 1. 扩容对象

| 项目 | 内容 |
| :--- | :--- |
| 服务名称 | `course-service`（课程服务） |
| 职责 | 课程创建、课程状态查询、预约时课程名额扣减 |
| 数据库 | 容器 `mysql-course`，数据库 `course_db`，表 `courses` |
| 写接口（经网关） | `POST /api/courses`，创建课程并返回课程 id |
| 读接口（经网关） | `GET /api/courses/{id}/check`，返回课程名称、容量、已约人数以及处理请求的 `instanceId` |
| 请求入口 | `gateway-service:8080` → `/api/courses/**` → Nacos 注册发现 → `course-service` 实例 |

读接口返回的 `instanceId` 形如 `<容器 hostname>:8082`，可以直接用于识别请求由哪个实例处理。

### 2. 三个阶段的部署方式

| 阶段 | 实例数 | 部署方式 | 说明 |
| :--- | :--- | :--- | :--- |
| 单实例基线 | 1 | `docker compose up -d --scale course-service=1` | 新建一条带实验标识的课程记录，保存记录 id、关键字段和原容器 ID |
| 双实例运行 | 2 | `docker compose up -d --scale course-service=2` | 两个实例共享 `mysql-course`，网关在实例间负载均衡 |
| 恢复单实例 | 1 | `docker start <原容器>` 后 `docker compose up -d --scale course-service=1` | 两个实例的数据都保留，网关核对记录仍存在 |

### 3. 组件对应关系

```text
                 ┌─────────────────┐
  HTTP 请求 ───▶ │ gateway-service │  8080，/api/courses/**
                 └────────┬────────┘
                          │ lb://course-service（Nacos 注册发现）
              ┌───────────┴───────────┐
              ▼                       ▼
   course-service 实例 A     course-service 实例 B
   （容器 hostname:8082）     （容器 hostname:8082）
              │                       │
              └───────────┬───────────┘
                          ▼
              mysql-course:3306 / course_db / courses
```

| 组件 | 作用 |
| :--- | :--- |
| gateway-service | 统一入口，按路径转发，使用 `lb://course-service` 从 Nacos 获取实例列表 |
| Nacos | 两个 `course-service` 实例以同一个服务名注册，实例地址（IP:8082）不同 |
| course-service ×2 | 无状态应用实例，只处理请求，不保存本地业务数据 |
| mysql-course | 唯一业务数据来源，两个实例连接同一个 `course_db` |

### 4. 为什么两个实例需要访问同一份业务数据

两个 `course-service` 实例是无状态应用：实例本身不保存课程数据，课程数据只存放在
`course_db.courses` 表里。如果每个实例各自使用内存或容器本地文件保存业务数据，
那么在扩容后，请求被分发到另一个实例时会读不到原实例写入的数据；缩容或容器重建后数据还会丢失。
因此两个实例必须连接同一个 `mysql-course`，保证扩容前后、停实例前后读取到的都是同一份数据。

### 5. 数据库连接数变化

每个 `course-service` 实例都有自己的 HikariCP 连接池，Nacos 配置中
`spring.datasource.hikari.maximum-pool-size` 为 5。单实例时最多占用 5 个数据库连接，
扩容到 2 个实例后最多占用 10 个连接。应用实例越多，数据库连接总数和并发查询压力越大，
当实例数量继续增加时，需要同时评估 MySQL 的 `max_connections`、连接池上限和实例数量。

## 二、多实例配置

### 1. 关键配置（compose.yaml）

`course-service` 在现有 Compose 文件中已经满足扩容要求，本次不需要修改业务代码：

```yaml
  course-service:
    build: ./services/course-service
    restart: unless-stopped
    ports:
      - "127.0.0.1::8082"      # 宿主机端口随机映射，多个实例不会端口冲突
    environment:
      - SERVER_PORT=8082
      - DB_HOST=mysql-course   # 两个实例连接同一个数据库
      - NACOS_SERVER_ADDR=nacos:8848
      - NACOS_USERNAME=nacos
      - NACOS_PASSWORD=${NACOS_PASSWORD}
    depends_on:
      mysql-course:
        condition: service_healthy
      nacos:
        condition: service_started
    networks:
      - gym-network
```

能够直接扩容的关键点：

- 没有设置固定 `container_name`，Compose 可以创建 `course-service-1`、`course-service-2` 两个容器；
- 宿主机端口使用 `127.0.0.1::8082` 随机映射，不会因固定 8082 端口而冲突；
- 两个实例通过同一个服务名 `course-service` 注册到 Nacos，实例地址（IP:8082）不同；
- 网关使用 `lb://course-service`，按注册发现转发请求，不固定到某个实例地址。

补充说明：项目里 `user-service`、`booking-service`、`gateway-service` 仍保留固定
`container_name` 和固定宿主机端口，只用于单实例场景；如果后续也要扩容这些服务，
需要先去掉固定容器名、把端口改为随机映射。

### 2. 扩容命令与启动结果

```bash
# 扩容到 2 个实例
docker compose up -d --scale course-service=2

# 查看实例状态
docker compose ps --format 'table {{.Name}}\t{{.Status}}'
```

启动结果：`course-service` 两个容器均处于运行状态，两个实例在 Nacos 中都以
`course-service` 名称健康注册，并连接同一个 `mysql-course` 数据库。

## 三、扩容验证

### 1. 验证脚本

```bash
bash scripts/scaling-test.sh
```

脚本通过网关完成全部业务请求，自动执行并核对以下阶段（等待上限 120 秒，失败返回非零退出码）：

1. 缩容到单实例作为基线，新建课程记录，记录 id、名称、容量和原容器 ID；
2. 扩容到 2 个实例，重复通过网关读取同一条记录，确认两个实例都处理了请求且读到相同数据；
3. 停止扩容前的原容器，等待网关发现刷新后，读取原记录并新建一条记录读回；
4. 恢复原容器并缩容到 1 个实例，核对上述两条记录仍然存在、关键字段一致。

脚本使用带时间戳的课程名称区分实验数据，不会清空已有业务数据，可重复运行。

### 2. 实际运行结果（2026-12-07）

```text
=== 1. 单实例基线：新建一条带实验标识的课程 ===
课程记录：id=39 name=scaling-demo-20261207-193524 capacity=10
处理实例：instanceId=189136c7d16b:8082
原容器：hostname=189136c7d16b
原容器 ID：189136c7d16ba35fc7adb1c2f567423a6a71340a78b7204c04d5575a4cf69034
实例数量：1
[PASS] 单实例基线：课程 id=39 创建并读取成功，字段一致

=== 2. 扩容到 2 个实例 ===
[OK] 两个实例已运行
  container=189136c7d16b...
    hostname=189136c7d16b  instanceId=189136c7d16b:8082
  container=3071559474d5...
    hostname=3071559474d5  instanceId=3071559474d5:8082
  发现实例：189136c7d16b:8082
  发现实例：3071559474d5:8082
[PASS] 扩容后：同一条记录被 2 个实例处理
  3071559474d5:8082 返回：{"status":"OK","courseId":39,"courseName":"scaling-demo-20261207-193524","capacity":10,"bookedCount":0,"instanceId":"3071559474d5:8082"}
  189136c7d16b:8082 返回：{"status":"OK","courseId":39,"courseName":"scaling-demo-20261207-193524","capacity":10,"bookedCount":0,"instanceId":"189136c7d16b:8082"}
[PASS] 两个实例读取到同一份业务数据（id=39 name=scaling-demo-20261207-193524 capacity=10）

=== 3. 停止原实例并等待网关发现刷新 ===
[OK] 网关刷新完成（等待 11s），剩余实例：3071559474d5:8082
[PASS] 停止原实例后：网关转发到剩余实例 3071559474d5:8082
[PASS] 停止原实例后：仍能读取原记录 id=39
新建记录：id=40 name=scaling-demo-20261207-193524-2 处理实例=3071559474d5:8082
[PASS] 剩余单个实例完成写入与读取（id=40），运行实例数=1

=== 4. 恢复原实例并缩容到 1 个实例 ===
[OK] 原实例已恢复，当前 2 个实例
[OK] 已缩容到 1 个实例
[PASS] 缩容后：记录 id=39 仍存在，关键字段一致（instanceId=189136c7d16b:8082）
[PASS] 缩容后：记录 id=40 仍存在，关键字段一致（instanceId=189136c7d16b:8082）

=== 5. 汇总 ===
通过: 8，失败: 0
SCALING TEST PASSED
```

脚本连续运行两次均通过（第二次使用 id=39/40），说明验证流程可重复执行。

### 3. 识别请求处理实例的方式

- 读接口响应中的 `instanceId` 字段（实例 `hostname:8082`）直接标识处理请求的实例；
- `docker inspect -f '{{.Config.Hostname}}' <容器 ID>` 可以把 `instanceId` 映射回具体容器；
- 结合 `docker compose ps` 可以确认当前运行的实例数量与容器 ID。

### 4. 手动验证命令（可选）

```bash
# 登录获取 JWT
TOKEN=$(curl -s -X POST http://localhost:8080/api/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"username":"member","password":"root"}' | sed -n 's/.*"accessToken":"\([^"]*\)".*/\1/p')

# 通过网关创建课程
curl -s -X POST http://localhost:8080/api/courses \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"name":"manual-demo","capacity":10,"bookedCount":0}'

# 通过网关读取课程（观察 instanceId）
curl -s "http://localhost:8080/api/courses/<课程id>/check" -H "Authorization: Bearer $TOKEN"
```

## 四、复盘说明

### 1. 什么证据证明新增实例能够读取扩容前的数据

扩容前通过网关创建的课程 `id=39`（名称 `scaling-demo-20261207-193524`）保存在
`course_db.courses` 中。扩容到 2 个实例后，同一条 `id=39` 记录分别由
`189136c7d16b:8082` 和 `3071559474d5:8082` 两个实例返回，且 `courseName`、`capacity`、
`bookedCount` 字段完全一致；缩容到单实例后再次读取仍然一致。说明新实例读取的是
扩容前写入的同一份数据库数据，而不是只在某个实例内存中的数据。

### 2. 为什么停止一个应用实例后仍可继续服务

`course-service` 是无状态应用，业务数据都在共享的 `mysql-course` 中，任一实例都可以独立处理请求。
停止原实例后，剩余实例仍在 Nacos 中健康注册；Nacos 感知到原实例下线后更新实例列表，
网关的负载均衡把请求转发到剩余实例，因此业务仍可读写。本次实测等待约 11 秒完成发现刷新。

需要满足的就绪和依赖条件：

- 数据库和注册中心本身可用（MySQL、Nacos 不能同时挂掉）；
- 应用实例不保存本地会话或业务数据，依赖共享数据源；
- 存活实例保持健康心跳，Nacos 能及时剔除故障实例；
- 网关使用注册发现动态获取实例列表，不固定转发地址。

### 3. 数据库瓶颈时仅增加应用实例能否解决

不能。所有应用实例共享同一个数据库，增加实例只会增加数据库连接数和并发读写压力，
数据一致性、锁竞争、磁盘 IO 等瓶颈仍然集中在数据库上；数据库不可用时，应用实例再多也无法完成读写。
解决数据库瓶颈需要读写分离、分库分表、缓存、连接池上限调整等数据库层方案，
本次作业只验证应用实例层的扩容，数据库复制、分片、Outbox 和 Saga 仅在选择题中考查。

### 4. 本次遇到的现象与已核对的关键配置

没有遇到阻止扩容的配置错误，但观察到两个“发现刷新”现象：

1. 停止原实例后，网关并没有立刻停止转发到该实例，脚本等待约 11 秒、重试后才确认请求转发到剩余实例；
2. 扩容后新实例需要先注册到 Nacos 才会被网关发现，本次观察中旧实例先处理了多次请求，
   新实例注册完成后才开始分担流量。

因此扩容验证必须给实例启动、注册和网关发现刷新留出等待时间，以实例就绪后的结果为准。
已核对的关键配置：`course-service` 未设置固定 `container_name`、宿主机端口为随机映射、
两个实例通过 `DB_HOST=mysql-course` 连接同一个数据库、网关使用 `lb://course-service` 注册发现转发。
