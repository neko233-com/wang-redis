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
