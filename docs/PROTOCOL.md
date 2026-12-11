# Giao thức mạng (binary)

WebSocket, mỗi gói là **một binary frame**. Mọi số là **little-endian**. Byte đầu tiên là mã lệnh (opcode).
Hai phía cài đặt cùng bảng này: `server/proto/proto.go` (Go) và `client/src/proto.v` (V). Đổi gì thì tăng `Version`.

Kiểu dữ liệu:

| Kiểu | Kích thước | Ghi chú |
|---|---|---|
| `u8 i8 u16 i16 u32 i32` | 1/1/2/2/4/4 | |
| `str` | 1 + n | `u8` độ dài + UTF-8 (tối đa 255 byte) |
| `pos` | 4 | `i16 x, i16 z` theo **cm** (±327 m); thế giới nằm trong ±120 m |
| `yaw` | 1 | `u8`, 256 bước cho 360° (0 = hướng +z) |

## Client → Server

| Op | Tên | Nội dung |
|---|---|---|
| 1 | Hello | `u16 version, str token, str name` — token rỗng = người chơi mới |
| 2 | Choose | `u8 element, str name` — chọn rồng con (0 Lửa, 1 Băng, 2 Lá) |
| 3 | Input | `i8 dx, i8 dz` — joystick, −127..127 (0,0 = đứng yên). Gửi khi đổi hướng và mỗi 250 ms |
| 4 | Respawn | — |
| 5 | Ping | `u32 client_ms` |

## Server → Client

| Op | Tên | Nội dung |
|---|---|---|
| 1 | Welcome | `u16 version, u16 my_id, str token, str name, u8 element, u8 evolution, pos, u32 world_seed, Stats` |
| 2 | Snapshot | `u32 tick, u16 n, Entity × n, u16 gone, u16 id × gone` (10 lần/giây, chỉ các thực thể trong 45 m) |
| 3 | Cast | `u16 caster, u8 skill, u16 target, pos target_pos, u8 count` — để client vẽ đòn đánh / đạn |
| 4 | Damage | `u16 target, u16 source, u32 amount, u8 flags` (1 = chí mạng, 2 = hồi máu) |
| 5 | Death | `u16 id, u16 killer` |
| 6 | Stats | `Stats` của chính mình |
| 7 | LevelUp | `u16 id, u16 level` |
| 8 | Pong | `u32 client_ms` |
| 9 | Notice | `u8 kind, str text` (0 thông tin, 1 boss, 2 cảnh báo) |
| 10 | NeedDragon | — (tài khoản mới: mở màn chọn rồng) |
| 11 | Reward | `u16 from, u32 exp, u32 gold` |

`Stats` = `u16 level, u32 exp, u32 exp_next, u32 gold, i32 hp, i32 max_hp, u16 atk, u32 kills`

`Entity` = `u16 id, u8 flags, pos, yaw, u8 hp (0..255 = phần trăm máu), u8 state`, và nếu `flags & 1` (lần đầu
thấy thực thể này): `u8 kind, u8 species, u16 level, str name`.

- `kind`: 0 người chơi (species = hệ rồng), 1 quái (species = loại quái, xem `server/game/data.go`).
- `state`: 0 đứng, 1 di chuyển, 2 tấn công, 3 chết.

Kỹ năng (`Cast.skill`): 1 Cào, 2 Cầu lửa, 3 Luồng đạn (`count` viên), 10 quái cắn/cào, 11 nhện phun tơ,
12 boss dậm đất (vùng tròn tại `target_pos`), 13 heo rừng húc, 14 ong chích.

Một snapshot điển hình (30 thực thể đã biết) ≈ 7 + 30 × 10 = 307 byte → ~3 KB/s mỗi người chơi.
