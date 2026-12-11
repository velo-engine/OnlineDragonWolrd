// dragonworld: the game server. Clients connect with a websocket to /ws and speak the binary protocol of
// docs/PROTOCOL.md.
//
//	go run ./cmd/dragonworld                       # PostgreSQL from DATABASE_URL (or .env), port 7350
//	go run ./cmd/dragonworld -mem                  # no database: players live in memory
//	go run ./cmd/dragonworld -addr :9000 -db postgres://user:pass@host/db
package main

import (
	"bufio"
	"context"
	"flag"
	"log"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
	"unicode/utf8"

	"github.com/gorilla/websocket"

	"dragonworld/game"
	"dragonworld/proto"
	"dragonworld/store"
)

func main() {
	loadEnv()
	addr := flag.String("addr", envOr("DRAGON_ADDR", ":7350"), "listen address")
	dbURL := flag.String("db", envOr("DATABASE_URL", "postgres://localhost:5432/dragonworld?sslmode=disable"), "PostgreSQL URL")
	mem := flag.Bool("mem", false, "keep players in memory (no database)")
	flag.Parse()

	var st store.Store
	if *mem {
		st = store.NewMemory()
		log.Print("store: memory (players are lost on restart)")
	} else {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		pg, err := store.OpenPG(ctx, *dbURL)
		cancel()
		if err != nil {
			log.Fatalf("PostgreSQL %s: %v (use -mem to play without a database)", redact(*dbURL), err)
		}
		st = pg
		log.Printf("store: PostgreSQL %s", redact(*dbURL))
	}
	saver := store.NewAsync(st)
	world := game.NewWorld(saver)
	stop := make(chan struct{})
	worldDone := make(chan struct{})
	go func() { world.Run(stop); close(worldDone) }()

	srv := &Server{world: world, store: st}
	mux := http.NewServeMux()
	mux.HandleFunc("/ws", srv.handleWS)
	mux.HandleFunc("/health", func(w http.ResponseWriter, _ *http.Request) { _, _ = w.Write([]byte("ok")) })
	hs := &http.Server{Addr: *addr, Handler: mux}
	go func() {
		log.Printf("Dragon World server on %s (ws://<host>%s/ws)", *addr, *addr)
		if err := hs.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatal(err)
		}
	}()

	sig := make(chan os.Signal, 1)
	signal.Notify(sig, os.Interrupt, syscall.SIGTERM)
	<-sig
	log.Print("shutting down")
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	_ = hs.Shutdown(ctx)
	cancel()
	close(stop)
	<-worldDone
	saver.Close()
	st.Close()
}

type Server struct {
	world *game.World
	store store.Store
}

var upgrader = websocket.Upgrader{
	ReadBufferSize:  1024,
	WriteBufferSize: 4096,
	CheckOrigin:     func(*http.Request) bool { return true }, // browser (WebGL) builds come from any origin
}

// conn: one client. Its writes go through a buffered channel drained by writeLoop; a client too slow to keep up
// is disconnected instead of slowing the world.
type conn struct {
	ws     *websocket.Conn
	out    chan []byte
	once   sync.Once
	closed chan struct{}
}

func (c *conn) Send(b []byte) {
	select {
	case <-c.closed:
	case c.out <- b:
	default:
		log.Print("client too slow, disconnecting")
		c.Close()
	}
}

func (c *conn) Close() {
	c.once.Do(func() {
		close(c.closed)
		_ = c.ws.Close()
	})
}

func (c *conn) writeLoop() {
	ping := time.NewTicker(20 * time.Second)
	defer ping.Stop()
	for {
		select {
		case <-c.closed:
			return
		case b := <-c.out:
			_ = c.ws.SetWriteDeadline(time.Now().Add(10 * time.Second))
			if err := c.ws.WriteMessage(websocket.BinaryMessage, b); err != nil {
				c.Close()
				return
			}
		case <-ping.C:
			_ = c.ws.WriteControl(websocket.PingMessage, nil, time.Now().Add(5*time.Second))
		}
	}
}

func (s *Server) handleWS(w http.ResponseWriter, r *http.Request) {
	ws, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		return
	}
	ws.SetReadLimit(1024)
	c := &conn{ws: ws, out: make(chan []byte, 256), closed: make(chan struct{})}
	go c.writeLoop()
	defer c.Close()

	var player *game.Player
	var pending *game.Record // a new account waiting for Choose
	defer func() {
		if player != nil {
			p := player
			s.world.Do(func(w *game.World) { w.Leave(p) })
		}
	}()
	for {
		_ = ws.SetReadDeadline(time.Now().Add(60 * time.Second))
		kind, data, err := ws.ReadMessage()
		if err != nil {
			return
		}
		if kind != websocket.BinaryMessage || len(data) == 0 {
			continue
		}
		rd := proto.NewReader(data[1:])
		switch data[0] {
		case proto.CHello:
			if player != nil || pending != nil {
				continue
			}
			ver := rd.U16()
			token := rd.Str()
			name := cleanName(rd.Str())
			if rd.Err != nil || ver != proto.Version {
				notice(c, 2, "Phiên bản game đã cũ, hãy cập nhật.")
				return
			}
			ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
			rec, err := s.store.ByToken(ctx, token)
			cancel()
			if token == "" || err == store.ErrNotFound {
				pending = &game.Record{Name: name}
				c.Send([]byte{proto.SNeedDragon})
				continue
			} else if err != nil {
				log.Printf("load player: %v", err)
				notice(c, 2, "Máy chủ đang bận, thử lại sau.")
				return
			}
			player = s.join(c, rec)
		case proto.CChoose:
			if pending == nil || player != nil {
				continue
			}
			elem := int(rd.U8())
			name := cleanName(rd.Str())
			if rd.Err != nil || elem < 0 || elem > 2 {
				continue
			}
			if name != "" {
				pending.Name = name
			}
			pending.Element = elem
			pending.Level = 1
			pending.HP = game.MaxHP(1)
			ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
			rec, err := s.store.Create(ctx, *pending)
			cancel()
			if err != nil {
				log.Printf("create player: %v", err)
				notice(c, 2, "Không tạo được nhân vật, thử lại sau.")
				return
			}
			pending = nil
			player = s.join(c, rec)
		case proto.CInput:
			dx, dz := rd.I8(), rd.I8()
			if player != nil && rd.Err == nil {
				p := player
				s.world.Do(func(w *game.World) { w.Input(p, dx, dz) })
			}
		case proto.CRespawn:
			if player != nil {
				p := player
				s.world.Do(func(w *game.World) { w.Respawn(p) })
			}
		case proto.CPing:
			t := rd.U32()
			if player != nil && rd.Err == nil {
				p := player
				s.world.Do(func(w *game.World) { w.Pong(p, t) })
			}
		}
	}
}

// join hands the player to the world goroutine and waits for it.
func (s *Server) join(c *conn, rec game.Record) *game.Player {
	done := make(chan *game.Player, 1)
	s.world.Do(func(w *game.World) { done <- w.Join(c, rec) })
	return <-done
}

func notice(c *conn, kind uint8, text string) {
	m := proto.NewWriter(proto.SNotice, 2+len(text))
	m.U8(kind)
	m.Str(text)
	c.Send(m.B)
	time.Sleep(100 * time.Millisecond) // let the writer send it before the connection closes
}

// cleanName: printable, at most 16 characters, "Rồng Con" when empty.
func cleanName(s string) string {
	s = strings.TrimSpace(s)
	var b strings.Builder
	n := 0
	for _, r := range s {
		if r < 32 || r == utf8.RuneError {
			continue
		}
		if n == 16 {
			break
		}
		b.WriteRune(r)
		n++
	}
	if b.Len() == 0 {
		return "Rồng Con"
	}
	return b.String()
}

func envOr(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}

// loadEnv reads KEY=VALUE lines of ../.env or .env (the repository's) into the environment, without overriding.
func loadEnv() {
	for _, p := range []string{".env", filepath.Join("..", ".env")} {
		f, err := os.Open(p)
		if err != nil {
			continue
		}
		sc := bufio.NewScanner(f)
		for sc.Scan() {
			line := strings.TrimSpace(sc.Text())
			if line == "" || strings.HasPrefix(line, "#") {
				continue
			}
			k, v, ok := strings.Cut(line, "=")
			if ok && os.Getenv(strings.TrimSpace(k)) == "" {
				_ = os.Setenv(strings.TrimSpace(k), strings.TrimSpace(v))
			}
		}
		f.Close()
	}
}

func redact(url string) string {
	if at := strings.LastIndex(url, "@"); at > 0 {
		if i := strings.Index(url, "://"); i > 0 && i < at {
			return url[:i+3] + "***" + url[at:]
		}
	}
	return url
}
