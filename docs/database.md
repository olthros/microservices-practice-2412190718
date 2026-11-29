# 数据库设计文档 (作业 04 持久化阶段)

## 数据库实例拆分

微服务阶段将三个业务服务的数据库拆分到三个独立的 MySQL 实例中，实现存储层完全隔离：

| 容器 | 数据库 | 使用方 |
| :--- | :--- | :--- |
| mysql-user | user_db | user-service |
| mysql-course | course_db | course-service |
| mysql-booking | booking_db | booking-service |

每个实例挂载独立数据卷（`mysql_user_data` / `mysql_course_data` / `mysql_booking_data`），
通过 `MYSQL_DATABASE` 环境变量在实例初始化时创建各自的数据库，服务通过 `DB_HOST` 连接自己的实例。

## 表结构说明

### 1. members (会员表) —— user_db
| 字段名 | 类型 | 约束 | 说明 |
| :--- | :--- | :--- | :--- |
| id | BIGINT | 主键, 自增 | 会员唯一标识 |
| name | VARCHAR(255) | NOT NULL | 会员姓名 |
| remaining_sessions | INT | 无 | 剩余课时数 |

### 2. user_accounts (账号表) —— user_db
| 字段名 | 类型 | 约束 | 说明 |
| :--- | :--- | :--- | :--- |
| id | BIGINT | 主键, 自增 | 账号唯一标识 |
| username | VARCHAR(50) | NOT NULL, UNIQUE | 登录用户名 |
| password_hash | VARCHAR(100) | NOT NULL | BCrypt 密码哈希 |
| role | VARCHAR(20) | NOT NULL | ADMIN / MEMBER |
| enabled | BIT | NOT NULL | 是否启用 |

### 3. courses (课程表) —— course_db
| 字段名 | 类型 | 约束 | 说明 |
| :--- | :--- | :--- | :--- |
| id | BIGINT | 主键, 自增 | 课程唯一标识 |
| name | VARCHAR(255) | NOT NULL | 课程名称 |
| capacity | INT | NOT NULL | 课程容量 |
| booked_count | INT | NOT NULL | 已预约人数 |

### 4. bookings (预约记录表) —— booking_db
| 字段名 | 类型 | 约束 | 说明 |
| :--- | :--- | :--- | :--- |
| id | BIGINT | 主键, 自增 | 预约记录唯一标识 |
| member_id | BIGINT | NOT NULL | 预约会员 id（快照） |
| member_name | VARCHAR(255) | 无 | 预约会员姓名（快照） |
| course_id | BIGINT | NOT NULL | 预约课程 id（快照） |
| course_name | VARCHAR(255) | 无 | 预约课程名称（快照） |
| booked_count | INT | NOT NULL | 预约成功时课程已约人数 |
| status | VARCHAR(32) | NOT NULL | 预约结果（SUCCESS） |
| created_at | TIMESTAMP | NOT NULL | 预约时间 |

booking-service 在跨服务预约流程（校验会员 → 校验课程 → 扣减名额）全部成功后，
向 booking_db 写入一条预约记录，并向客户端返回 bookingId。查询接口：
`GET /api/book/{bookingId}`、`GET /api/book/member/{memberId}`。

## 表关系说明

会员与课程通过 booking-service 的“预约行为”产生业务关联，预约记录保存在
booking_db 的 bookings 表中。课程名额扣减由 course-service 在自身事务中
通过条件更新（`booked_count < capacity`）保证并发安全。

## 测试数据准备方式

使用 Spring Data JPA 在 `BookingServiceTest.java` 等测试中通过代码直接构建实体
(`new Member`, `new Course`) 并保存，实现数据准备。各服务测试环境使用 H2 内存数据库
（user_db / course_db / booking_db），保证测试可重复执行、不依赖真实 MySQL。
