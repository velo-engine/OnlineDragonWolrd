// Package store keeps player records in PostgreSQL (or in memory for tests and local play without a database).
package store

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"log"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"dragonworld/game"
)

var ErrNotFound = errors.New("player not found")

type Store interface {
	// ByToken loads a player by its login token.
	ByToken(ctx context.Context, token string) (game.Record, error)
	// Create adds a new player (it gets a token and an id).
	Create(ctx context.Context, r game.Record) (game.Record, error)
	// Write saves a record (by id).
	Write(ctx context.Context, r game.Record) error
	Close()
}

func NewToken() string {
	b := make([]byte, 16)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}

// ---------- PostgreSQL ----------

const schema = `
CREATE TABLE IF NOT EXISTS players (
	id         BIGSERIAL PRIMARY KEY,
	token      TEXT NOT NULL UNIQUE,
	name       TEXT NOT NULL,
	element    SMALLINT NOT NULL DEFAULT 0,
	evolution  SMALLINT NOT NULL DEFAULT 0,   -- 0 = rồng con; dành cho tính năng tiến hóa
	level      INT NOT NULL DEFAULT 1,
	exp        INT NOT NULL DEFAULT 0,
	gold       INT NOT NULL DEFAULT 0,
	kills      INT NOT NULL DEFAULT 0,
	hp         REAL NOT NULL DEFAULT 0,
	x          REAL NOT NULL DEFAULT 0,
	z          REAL NOT NULL DEFAULT 0,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS players_level_idx ON players (level DESC, exp DESC);
`

type PG struct{ pool *pgxpool.Pool }

func OpenPG(ctx context.Context, url string) (*PG, error) {
	pool, err := pgxpool.New(ctx, url)
	if err != nil {
		return nil, err
	}
	if err := pool.Ping(ctx); err != nil {
		pool.Close()
		return nil, err
	}
	if _, err := pool.Exec(ctx, schema); err != nil {
		pool.Close()
		return nil, err
	}
	return &PG{pool: pool}, nil
}

const cols = `id, token, name, element, evolution, level, exp, gold, kills, hp, x, z`

func scan(row pgx.Row) (game.Record, error) {
	var r game.Record
	var hp, x, z float32
	err := row.Scan(&r.ID, &r.Token, &r.Name, &r.Element, &r.Evolution, &r.Level, &r.Exp, &r.Gold, &r.Kills, &hp, &x, &z)
	r.HP, r.X, r.Z = float64(hp), float64(x), float64(z)
	if errors.Is(err, pgx.ErrNoRows) {
		return r, ErrNotFound
	}
	return r, err
}

func (s *PG) ByToken(ctx context.Context, token string) (game.Record, error) {
	return scan(s.pool.QueryRow(ctx, `SELECT `+cols+` FROM players WHERE token = $1`, token))
}

func (s *PG) Create(ctx context.Context, r game.Record) (game.Record, error) {
	r.Token = NewToken()
	if r.Level < 1 {
		r.Level = 1
	}
	return scan(s.pool.QueryRow(ctx, `INSERT INTO players (token, name, element, evolution, level, exp, gold, kills, hp, x, z)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11) RETURNING `+cols,
		r.Token, r.Name, r.Element, r.Evolution, r.Level, r.Exp, r.Gold, r.Kills, r.HP, r.X, r.Z))
}

func (s *PG) Write(ctx context.Context, r game.Record) error {
	_, err := s.pool.Exec(ctx, `UPDATE players SET name = $2, element = $3, evolution = $4, level = $5, exp = $6,
		gold = $7, kills = $8, hp = $9, x = $10, z = $11, updated_at = now() WHERE id = $1`,
		r.ID, r.Name, r.Element, r.Evolution, r.Level, r.Exp, r.Gold, r.Kills, r.HP, r.X, r.Z)
	return err
}

func (s *PG) Close() { s.pool.Close() }

// ---------- memory ----------

type Memory struct {
	mu   sync.Mutex
	byID map[int64]game.Record
	next int64
}

func NewMemory() *Memory { return &Memory{byID: map[int64]game.Record{}} }

func (m *Memory) ByToken(_ context.Context, token string) (game.Record, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	for _, r := range m.byID {
		if r.Token == token {
			return r, nil
		}
	}
	return game.Record{}, ErrNotFound
}

func (m *Memory) Create(_ context.Context, r game.Record) (game.Record, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.next++
	r.ID = m.next
	r.Token = NewToken()
	if r.Level < 1 {
		r.Level = 1
	}
	m.byID[r.ID] = r
	return r, nil
}

func (m *Memory) Write(_ context.Context, r game.Record) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.byID[r.ID] = r
	return nil
}

func (m *Memory) Close() {}

// ---------- async writer ----------

// Async saves records on its own goroutine, so the world never waits for the database. Only the newest record of
// each player is written.
type Async struct {
	s       Store
	mu      sync.Mutex
	pending map[int64]game.Record
	wake    chan struct{}
	done    chan struct{}
}

func NewAsync(s Store) *Async {
	a := &Async{s: s, pending: map[int64]game.Record{}, wake: make(chan struct{}, 1), done: make(chan struct{})}
	go a.loop()
	return a
}

func (a *Async) Save(r game.Record) {
	if r.ID == 0 {
		return
	}
	a.mu.Lock()
	a.pending[r.ID] = r
	a.mu.Unlock()
	select {
	case a.wake <- struct{}{}:
	default:
	}
}

func (a *Async) flush() {
	a.mu.Lock()
	batch := a.pending
	a.pending = map[int64]game.Record{}
	a.mu.Unlock()
	for _, r := range batch {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		if err := a.s.Write(ctx, r); err != nil {
			log.Printf("save %d (%s): %v", r.ID, r.Name, err)
		}
		cancel()
	}
}

func (a *Async) loop() {
	for {
		select {
		case <-a.wake:
			a.flush()
		case <-a.done:
			a.flush()
			return
		}
	}
}

// Close writes what is left.
func (a *Async) Close() { close(a.done); time.Sleep(50 * time.Millisecond); a.flush() }
