# Dragon World — game online nhập vai kiểu MU, màn dọc

Người chơi chọn một **rồng con** (Lửa / Băng / Lá), đi bằng **joystick**, rồng **tự tung skill** khi quái vào tầm:
**Cào** (cận chiến), **Cầu lửa** (nổ lan), **Luồng đạn** (6 viên đuổi mục tiêu). Quái: cừu, ong, nhện (bắn tơ làm chậm),
sói (lao tới), lợn rừng, và boss **Vua Sói** (dậm đất diện rộng, gọi sói khi còn 50% máu). Có lên cấp, vàng, hồi sinh,
cột `evolution` trong DB để làm tính năng tiến hóa sau.

```
client/   Velo (V) — 3D, particle effects, HUD, joystick, menu
server/   Go — thế giới 20 tick/s, AI quái, combat, lưu PostgreSQL
docs/PROTOCOL.md  giao thức nhị phân (little-endian)
tools/moss/       sinh ảnh UI, model 3D có rig + animation qua MOSS API
```

## Chạy

Database (chọn một):

```bash
docker compose up -d
```

```bash
createdb dragonworld
```

Server (đọc `DATABASE_URL`, mặc định `postgres://localhost:5432/dragonworld?sslmode=disable`; Docker thì dùng `postgres://dragon:dragon@localhost:5432/dragonworld?sslmode=disable`):

```bash
cd server && go run ./cmd/dragonworld
```

Không có DB thì chơi thử với `-mem` (mất dữ liệu khi tắt). Cổng mặc định `:7350` (`-addr` hoặc `DRAGON_ADDR`).

Client:

```bash
cd client && v run .
```

Tham số: `--server ws://host:7350/ws`, `--name Ten`, `--auto` (tự vào game, tự chọn rồng — để test), `--quit-after 10`.
Trên desktop có thể dùng WASD / phím mũi tên thay joystick.

## Mạng

WebSocket, mỗi gói một frame nhị phân. Vị trí gửi dạng `i16` centimet, hướng 1 byte, máu 1 byte (%),
snapshot 10 lần/s chỉ chứa thực thể trong bán kính 45 m; thông tin tĩnh (loài, tên, cấp) chỉ gửi lần đầu thấy.
Đo thực tế: ~2.5 KB/s xuống, ~40 B/s lên khi đang đánh quái. Client dự đoán chuyển động và nội suy quái.
Token đăng nhập lưu trong máy, nên mở lại game là vào đúng nhân vật cũ.

## Tài nguyên (MOSS API)

Key nằm trong `.env` (`MOSS_API_KEY`, không commit). Sinh lại / tiếp tục (có thể dừng giữa chừng):

```bash
python3 tools/moss/gen_assets.py
```

Kết quả: `client/assets/models/*.glb` (rig + idle/run/punch), `client/assets/ui/*` (chân dung, icon skill, nền menu),
`client/assets/textures/*` (sky, cỏ/đất/đá/cát cho terrain). Khi model chưa có, client vẽ nhân vật bằng hình khối
có animation thủ công, nên game vẫn chơi được.

## Engine (Velo) — phần thêm mới

`render3d.Terrain3D` (heightmap noise, splat 4 lớp, vẽ đường, `height_at`), `render3d.Skybox3D` (panorama hoặc trời
procedural có mặt trời và mây), `Particles3D.emit_at`. Xem `velo/doc/3d/README.md`.
