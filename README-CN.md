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
发送凭据。通用二进制命令值、RESP3、Cluster、Sentinel、模式订阅、
连接池等待完成；独立有界二进制订阅见下方；事务、流水线见后续契约，普通数组嵌套错误项明确拒绝。底层 I/O 某些错误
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

## 有界本地 AUTH 与事务

`ConnectLocalAuthenticated` 仅接受规范 `127.0.0.1:端口`，可选 ACL 用户名及调用方提供密码；连接和认证共享 1–60000 ms 截止时间，失败返回已关闭客户端及固定错误，不输出或缓存凭据。明文 AUTH 禁止用于不可信远程网络；TLS 尚未支持。

`TryTransaction` 先一次性校验 1–64 条白名单命令，再检查 MULTI 的 `+OK`、各命令的 `+QUEUED`，最后才执行 EXEC。单次有界截止时间、1 MiB 请求和总回复结构限制。EXEC 前失败关闭且无事务写入，`UnknownOutcome=false`；尝试 EXEC 后遇到传输或报文错误，关闭、无部分结果且 `UnknownOutcome=true`，禁止自动重放。合法 EXEC 数组保持顺序及每条命令错误，`Committed=true` 不代表全部成功；Redis 运行时错误不回滚其他命令。调用方可事先 WATCH，null EXEC 数组为已知冲突而非不确定提交。

真实本机 Redis 8.0.2 独占 ACL 随机端口服务，VM/native 各通过认证失败、重新显式连接、事务执行结果、运行时 WRONGTYPE 后其他命令成功、队列拒绝无写入及 WATCH 冲突。新增本地 TCP 模拟四类不确定结果用例（1 项）及原 14 项测试 VM/native 各通过；严格所有权通过。仅清理自己的临时服务、凭据和构建文件，不触碰已有 Redis。不代表远程 TLS、跨平台或生产集群验收。

## 独立有界单频道订阅

`ConnectLocalSubscribed` 单独占有 RESP2 socket，规范 127.0.0.1 本地
ACL 认证、SUBSCRIBE 和 ACK 共用截止时间。频道 UTF-8 1–1024 字节，
1–60000 ms，单帧 64 B–16 MiB。普通命令不能混用该连接。
`Receive` 返回一条完整二进制 `Payload:bytes`，保留 NUL、空值及
非 UTF-8 字节，`Utf8` 标识文本安全；未读任何帧字节才可能返回
idle。部分帧超时、错误频道、畸形/超限/EOF 或非预期 ACK 关闭；
`ReceiveWithCancellation` 20 ms 有界轮询 token，取消关闭，无部分数据。
`BeginUnsubscribe` 后继续 Receive，先交付 ACK 前排队消息，
等确切 count=0 ACK 才关闭；截止时间包含发送到 ACK，不能延长。
无内部无限队列、重放或自动重连；慢读者可能被服务端断开。
Redis Pub/Sub 非持久化，重新连接后业务自行同步权威状态。
该阶段仅单频道，下方扩展至多频道；不支持模式、远程/TLS 或生产跨平台保证。

真实独立本地 Redis 8.0.2 ACL（16 MiB，无持久化）Mac VM/native 均验证
错误认证、idle 保持连接、UTF-8/二进制/空消息、ACK 前消息顺序、取消、
超限关闭和显式重连无重放。10 个本地 TCP 场景定向 VM/native 通过，
严格 ownership；相邻实际 AuthTransaction VM/native 通过。
只清理自己启动的 Redis 进程、ACL 和临时目录，未改变用户服务。

### 有界二进制发布

`RedisClient.PublishBytesBounded(channel,payload,timeoutMs)` 在独立普通
连接发送精确 RESP2 PUBLISH，保留任意二进制 bytes，头/数据/尾共享
1–60000 ms 截止时间，频道 1–1024 UTF-8 字节，整请求 ≤1 MiB，回复受
配置上限限制。只接受规范非负整数，`Subscribers` 是 broker 匹配
连接数，不代表交付确认或持久化。已知服务端错误固定标识，不透出原始
细节，连接保持同步；本地校验不发送；派发后畸形/超限/超时/丢失
或写失败关闭且结果不确定，禁止自动重放。不要混用 MULTI 或订阅连接。

真实独立 Redis8.0.2 ACL Mac VM/native 验证公共 API 二进制发布至
单频道订阅（NUL/非 UTF-8/空 payload）、接收者数量 1/0、ACL 拒绝
已知且不回显细节并随后正常发送；原订阅生命周期及取消仍通过。
新增 9 场景定向 VM/native、严格 ownership 验证，未触碰用户服务；
无 TLS/cluster/持久交付或跨平台结论。

### 有界多频道精确订阅

`ConnectLocalSubscribedMany` 同一独立 socket 拥有 1–64 唯一 UTF-8
频道，每个 1–1024 字节，复制调用者列表；同一认证/订阅截止时间校验
ACK 顺序与递增计数。入场未完整 ACK 时异常/消息明确关闭而非丢弃。
单频道 `ConnectLocalSubscribed` 保留。通过 `ActiveCount`、
`IsSubscribed` 查询确认集合；兼容 Channel 字段仅剩一个频道时有值。

`BeginUnsubscribeChannels` 单次有界退订唯一有效子集，校验 ACK 顺序
和精确递减计数；尚未确认退订的频道及其他活跃频道仍按 wire 顺序交付。
每个中间或部分 ACK 为 `unsubscribed_channel`，部分完成 State 返回
subscribed；全部退订最后 `unsubscribed` 关闭。重复控制、非法子集不发；
迟到已撤销频道消息、错误 ACK、畸形/超时/取消关闭。不自动重放、无
内部无限队列、模式订阅或持久交付承诺。

真实独立 Redis8.0.2 ACL Mac VM/native AOT 验证 3 频道二进制发布/接收、
有序部分退订/排队消息/ACK、保留频道继续收、撤销频道 count=0、64
频道全量精确订阅/退订。相邻单频道及二进制发布/取消/ACL 拒绝同 fixture
通过。新增 8 TCP 场景 VM/native 定向通过，旧单频道1测试也通过，
严格 ownership；仅清理自有 Redis、ACL 和 scratch。

## 显式操作系统安全随机数

当前已验证桌面 Wang：每个新 session/lease/idempotency token 独立 Crypto.SecureRandomBytes(32)，成功 Result 原字节 Crypto.HexEncode 得64位小写 hex。熵失败未派发，不自动重试旧操作；存储 API 保持显式令牌，不内部生成或记录、不授予认证，不使用旧 UUID/Random 作为 bearer。

`TrustedRedisWireFactory.Open` 返回全新独立所有权 wire，根引擎只借用工厂完成 admission，并在同一绝对截止时间内固定 AUTH；该调用者提供 wire 的嵌入边界不证明 TLS/远端身份。复用原有界 pipeline/transaction/固定 job/session/quota/lease/idempotency/Streams/二进制 publish 及 RESP 解析，未增加任意脚本接口。wire-backed owner 拒绝旧 raw TryCommand，显式本地明文与独立订阅/取消保持。未知关闭、不隐式重试/重连。严格 ownership，新增 mock1/1及33个直接相关旧测试 VM/native stock0各通过，根不宣称 verified TLS。

wire-backed pipeline/transaction 保留顺序和已知 server-error 区分，顶层服务端错误正文固定 redacted `server_error`；明确本地兼容解析器保留历史文本语义。不记录凭证或业务数据。新增 mock、原解析/pipeline14项各 VM/native 定向通过。

可选 [verified TLS 子包](tls/README.md) 官方 stock0 raw TLS/no-ALPN，独立信任且 AUTH 前必须完成验证，私有有界操作所有者；明文/订阅兼容独立，无降级重放。严格预检及 stock0 冷安装实际 cached Redis7.4.12 TLS1.3-only 私有 loopback pipeline/transaction/二进制 Streams ACK/publish/ACL 通过；独立 CLI counter2/UTF8/1 stream/0 PEL，合成错误信任/AUTH/丢失/EXEC 前后7/7 无重放。v3 两行锁不变；AArch64 Kiri ARM64 Redis 与 amd64 目标 guest，非用户 DB/真实凭证/物理 x64 性能或 TLS PubSub 证明。

## Canonical source migration / 规范源码

Use `Redis` as code-visible alias, `src/Lib.wang` exact entry, and `RedisTls` for optional TLS child. Git origins and subdir are unchanged; lock one reviewed same-source commit. CWANG=0 Mac primary development compiler b7c9c8a64b3e: root strict ownership clean, local synthetic VM 34/34, optional TLS local same-candidate graph strict ownership clean (4 modules, 239 functions, 38 structs). No live Redis, current TLS peer or new platform claim for this source migration. Historical exact TLS-only peer receipts below/child README remain version-scoped.
