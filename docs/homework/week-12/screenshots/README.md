# week-12 截图指引

本目录存放「应用扩容与验证」作业的截图（PNG/JPG）。

## 截图 1：双实例运行状态（多实例配置）

```bash
cd /home/olthros/microservices-practice-2412190718
docker compose up -d --scale course-service=2
docker compose ps --format 'table {{.Name}}\t{{.Status}}'
```

应能看到两个 `course-service` 容器（`-1`、`-2`）均为 Up。截图保存为
`01-compose-two-instances.png`（用 `docker compose ps -a --format ... | grep course-service` 也可）。

## 截图 2：Nacos 服务实例列表（多实例配置）

1. 浏览器打开 <http://localhost:18080/>，用 `nacos` 账号登录（密码见 `.env` 的 `NACOS_PASSWORD`）；
2. 左侧「服务管理 → 服务列表」，找到 `course-service`；
3. 点「详情」可看到 2 个实例（IP:8082 不同，健康状态为 true）。

截图保存为 `02-nacos-two-instances.png`。

## 截图 3：扩容验证脚本运行结果（扩容验证）

```bash
bash scripts/scaling-test.sh
```

脚本会自动完成扩容、双实例读取、停止原实例、恢复缩容等步骤。截取脚本输出的
「通过: 8，失败: 0」与关键阶段（单实例基线 / 双实例实例 ID / 停止原实例后读取 / 缩容后核对）。
截图保存为 `03-scaling-test-passed.png`。

若想分开截图，可分别截：
- 单实例基线与原容器 ID（`100-scaling-test-1.png`）
- 双实例 instanceId 对比（`101-scaling-test-2.png`）
- 停止原实例后仍可读原记录（`102-scaling-test-3.png`）
- 缩容后两条记录仍在（`103-scaling-test-4.png`）

## 截图 4：网关响应中的实例标识（扩容验证）

手动通过网关交叉查询同一条课程，观察 `instanceId` 在扩容后是否由两个实例返回：

```bash
# 登录
TOKEN=$(curl -s -X POST http://localhost:8080/api/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"username":"member","password":"root"}' | sed -n 's/.*"accessToken":"\([^"]*\)".*/\1/p')

# 扩容后重复读取同一条课程（把 39 换成脚本创建记录的 id）
for i in 1 2 3 4 5 6; do
  curl -s "http://localhost:8080/api/courses/39/check" \
    -H "Authorization: Bearer $TOKEN"; echo
done
```

应能看到不同 `instanceId`（如 `xxx:8082`、`yyy:8082`），且 `courseName`、`capacity` 相同。
截图保存为 `04-gateway-instance-ids.png`（截图时注意 Token 不要入镜）。

## 截图 5：停止原实例后仍可读写（扩容验证）

```bash
# 查看当前两个实例的容器 ID 与 hostname
docker compose ps -q course-service | while read id; do
  echo "container=$id hostname=$(docker inspect -f '{{.Config.Hostname}}' "$id")"
done
# 停止脚本基线阶段记录的原实例（把 hostname 换成原实例的）
docker stop <原容器ID>
sleep 15
# 通过网关读取原记录（把 39 换成脚本创建记录的 id）
curl -s "http://localhost:8080/api/courses/39/check" -H "Authorization: Bearer $TOKEN"
```

应返回原课程记录，`instanceId` 为剩余实例。截图保存为 `05-failover-read.png`。

## 截图 6：缩容到单实例后数据仍在（扩容验证）

```bash
docker compose up -d --scale course-service=1
docker compose ps --format 'table {{.Name}}\t{{.Status}}'
```

再按脚本输出的记录 id 分别通过网关查询两条记录，字段应一致。截图保存为
`06-scale-down-data.png`。

## 提交提醒

- 第 2 题需要「配置、Compose 状态及 Nacos 实例截图」：用截图 1 + 截图 2；
- 第 3 题需要「验证截图」：用截图 3（可加截图 4、5、6）；
- 截图中不要出现密码、JWT Token 等敏感信息；
- 截图放到本目录后，注意一并提交到 Git。
