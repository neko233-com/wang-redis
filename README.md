# wang-redis

English | [简体中文](README-CN.md)

A synchronous RESP2 Redis client written in Wang, using native TCP byte buffers
and a shared bounded streaming/offline parser. One caller per connection.

## Supported

- Connect / ConnectUrl; PING, SELECT, GET/SET/SET EX/DEL/EXISTS/INCR
- HASH, LIST and PUBLISH command helpers; `Command` for ordinary string arguments
- `TryCommand` returns structured success, top-level Redis errors and explicit
  protocol errors; valid server errors do not discard a synchronized connection
- `RespDecodeChecked` parses exactly one complete offline reply, preserving
  null versus empty values; validates CRLF, signed integers, UTF-8 and bounds
- `AdoptSocket` transfers an open TCP connection to the client with custom
  receive cap and socket timeout. Default cap 16 MiB; line limit 8 KiB,
  nesting depth 32, 4096 total reply nodes.
- Bounded length before allocation and full reads/writes. Protocol failures
  close the connection; repeated `Close` is harmless.

```wang
import redis;
fn main() {
    var client = redis.Connect("127.0.0.1", 6379);
    Io.Println(client.Ping());
    client.Set("player:1", "Neko");
    Io.Println(client.Get("player:1"));
    client.Close();
}
```

## Limits

Plain TCP only; use a trusted local development server. AUTH is a plaintext
command helper, no TLS or credential protection. Do not send credentials over
untrusted networks. Invalid UTF-8 binary replies explicitly fail rather than
being silently replaced; binary value APIs, RESP3, Cluster, Sentinel, Pub/Sub
receive loops, transactions, pipelining, Lua and pooling remain outside this
implementation. Nested error items fail the reply rather than being converted
to ambiguous strings. `Command` retains trap-style error semantics; Net
transport errors may also trap, not all failures are recoverable.
The socket timeout is not a total operation or connect deadline.

## Test (2026-12-28)

Wang 1.0.9 release compiler, Apple Silicon:
`wang test tests --strict -j 1` and
`wang test tests --strict --native -j 1` each 9/9 passed, zero unsupported.
Real local TCP mock validates split UTF-8 bytes, binary rejection,
successive commands, recoverable top-level server error, oversize rejection,
idempotent close and exact wire request; offline tests cover signed integer
limits, null arrays, trailing bytes, bad CRLF and depth bounds.
No real Redis broker, WBC, Linux, Windows or TLS test this round.
