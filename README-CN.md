# wang-redis

[English](README.md) | 简体中文

纯 Wang 同步 RESP2 客户端，流式及离线检查共用有界字节解析器。
提供 Connect、ConnectUrl、Get、Set、哈希、列表、Publish 等常用 API。
TryCommand 区分正常结果、服务端顶层错误和协议错误；正常 Redis
错误不破坏连接，非法协议帧关闭连接且 Close 幂等。默认响应上限
16 MiB，单行 8 KiB，嵌套深度 32，最多 4096 个节点。
长度先校验再读取；UTF-8 按字节处理，拒绝非法 UTF-8 二进制回复，
不会用替换字符静默污染数据。RespDecodeChecked 区分 null 和空值，
拒绝尾部数据和错误 CRLF。

仅明文 TCP，AUTH 是明文命令，不具备 TLS 或凭据保护；不应对不可信网络
发送凭据。二进制值、RESP3、Cluster、Sentinel、Pub/Sub 接收循环、
事务、流水线及连接池待完成；嵌套错误项明确拒绝。底层 I/O 某些错误
仍可能 trap，超时不是绝对操作/连接截止时间。

2026-12-28，Apple Silicon Wang 1.0.9 VM/native 定向测试各 9/9 通过，
native 无 unsupported。覆盖真实 localhost TCP 模拟服务端、UTF-8
分段、非 UTF-8 拒绝、错误恢复、协议限制等。未进行真实 Redis、
WBC 或跨平台验证。

## 游戏后端分布式协调

AcquireLease 使用 Redis Lua 原子竞争、独立持久 fencing 计数及带 TTL
归属令牌；忙时返回正常未取得状态。RenewLease / ReleaseLease
比较令牌后原子更新，过期旧拥有者无法更新新拥有者的租约。
应用层每次使用新鲜不可预测的唯一令牌；下游存储必须主动校验 fencing
序号，计数器不得过期或被淘汰。单 Redis 主节点并非共识系统，故障切换、
备份回退可能导致状态回滚；网络错误后结果可能不确定，禁止盲目重试。
ClaimOnce 使用 SET NX PX 短期去重，不能保证跨业务操作 exactly-once。

新增本机 VM/native 单元各 10/10，真实隔离 localhost Redis 8.0.2
集成各 3/3；双连接争抢、旧令牌拒绝、续期、超过 2^53 的精确 fencing、
原子去重均通过。只启动并清理自己独享的临时 Redis 及夹具。
VM 测试 host 不导入 shell env，测试将 Lease.test.wang 中 Port/Prefix
代入已验证端口和唯一前缀后运行，详细见英文 README。


2026-12-29：旧声明迁移到 `const`；当前 Mac arm64 编译器严格 VM/native 各 10/10。未重新验证真实服务。


2026-12-29：新增 TryPipeline，最多 64 条白名单命令，整体请求/响应限额、绝对传输截止时间；命令按序返回，单条 Redis 错误不改变其余结果。发送后故障标记 UnknownOutcome 并关闭，不能自动重试。Mac arm64 严格 VM/native 各 14/14，隔离本机 Redis 8.0.2 实际 VM/AOT 均通过；无事务、TLS 或跨平台生产验收结论。
