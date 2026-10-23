// Package torrentbridge embeds BitTorrent and an authenticated, loopback-only
// range server inside the iOS process. No executable or remote companion runs.
package torrentbridge

import (
	"bytes"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"mime"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/anacrolix/torrent"
	"github.com/anacrolix/torrent/metainfo"
	"github.com/anacrolix/torrent/storage"
)

type Engine struct {
	mu            sync.RWMutex
	client        *torrent.Client
	tor           *torrent.Torrent
	selected      *torrent.File
	server        *http.Server
	listener      net.Listener
	root, token   string
	closed        bool
	fixtureClient *torrent.Client
}

type File struct {
	Index  int    `json:"index"`
	Name   string `json:"name"`
	Length int64  `json:"length"`
}
type Snapshot struct {
	Metadata  bool   `json:"metadata"`
	Files     []File `json:"files"`
	Peers     int    `json:"peers"`
	Completed int64  `json:"completed"`
	Total     int64  `json:"total"`
	PeerBytes int64  `json:"peerBytes"`
	Pieces    int    `json:"pieces"`
}

func config(path string) *torrent.ClientConfig {
	cfg := torrent.NewDefaultClientConfig()
	cfg.DataDir = path
	cfg.DefaultStorage = storage.NewFileWithCompletion(path, storage.NewMapPieceCompletion())
	cfg.ListenPort = 0
	cfg.NoDefaultPortForwarding = true
	cfg.DisableUTP = true // TCP peers, DHT and trackers; avoid native libutp on iOS.
	cfg.DisableWebtorrent = true
	cfg.EstablishedConnsPerTorrent = 30
	cfg.HalfOpenConnsPerTorrent = 8
	cfg.TotalHalfOpenConns = 16
	cfg.Seed = false
	cfg.AcceptPeerConnections = false
	return cfg
}

func NewEngine(path string) (*Engine, error) {
	if err := os.MkdirAll(path, 0700); err != nil {
		return nil, err
	}
	cl, err := torrent.NewClient(config(path))
	if err != nil {
		return nil, err
	}
	ln, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		cl.Close()
		return nil, err
	}
	secret := make([]byte, 32)
	if _, err = rand.Read(secret); err != nil {
		ln.Close()
		cl.Close()
		return nil, err
	}
	e := &Engine{client: cl, listener: ln, root: path, token: hex.EncodeToString(secret)}
	e.server = &http.Server{Handler: http.HandlerFunc(e.serve), ReadHeaderTimeout: 5 * time.Second, IdleTimeout: 30 * time.Second}
	go e.server.Serve(ln)
	return e, nil
}

func (e *Engine) AddMagnet(uri string) error {
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.closed {
		return errors.New("session closed")
	}
	if e.tor != nil {
		return errors.New("one torrent per playback session")
	}
	t, err := e.client.AddMagnet(uri)
	if err != nil {
		return err
	}
	e.tor = t
	return nil
}

func (e *Engine) AddTorrentFile(data []byte) error {
	mi, err := metainfo.Load(bytes.NewReader(data))
	if err != nil {
		return err
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.closed || e.tor != nil {
		return errors.New("session closed or already started")
	}
	e.tor, err = e.client.AddTorrent(mi)
	return err
}

func (e *Engine) Snapshot() string {
	e.mu.RLock()
	defer e.mu.RUnlock()
	s := Snapshot{Files: []File{}}
	if e.tor != nil && !e.closed {
		stats := e.tor.Stats()
		s.Peers = stats.ActivePeers
		s.PeerBytes = stats.PeerConns.BytesReadData.Int64()
		s.Pieces = stats.PiecesComplete
		select {
		case <-e.tor.GotInfo():
			s.Metadata = true
			for i, f := range e.tor.Files() {
				s.Files = append(s.Files, File{i, f.Path(), f.Length()})
			}
			s.Completed = e.tor.BytesCompleted()
			s.Total = e.tor.Length()
			if e.selected != nil {
				s.Completed = e.selected.BytesCompleted()
				s.Total = e.selected.Length()
			}
		default:
		}
	}
	b, _ := json.Marshal(s)
	return string(b)
}

func (e *Engine) SelectFile(index int) (string, error) {
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.closed || e.tor == nil {
		return "", errors.New("session unavailable")
	}
	select {
	case <-e.tor.GotInfo():
	default:
		return "", errors.New("metadata not ready")
	}
	files := e.tor.Files()
	if index < 0 || index >= len(files) {
		return "", errors.New("invalid video file index")
	}
	f := files[index]
	ext := strings.ToLower(filepath.Ext(f.Path()))
	if !isVideo(ext) {
		return "", errors.New("the selected torrent file is not a supported video")
	}
	if f.Length() <= 0 {
		return "", errors.New("empty video file")
	}
	e.selected = f
	// Only reader-demanded pieces and its bounded read-ahead are prioritized.
	// Seeking creates a new range reader and prioritizes the new position.
	return fmt.Sprintf("http://%s/%s/video%s", e.listener.Addr().String(), e.token, ext), nil
}

// DownloadSelected prioritizes the whole selected video for an explicit offline save.
func (e *Engine) DownloadSelected() error {
	e.mu.RLock()
	defer e.mu.RUnlock()
	if e.closed || e.selected == nil {
		return errors.New("no selected video")
	}
	e.selected.Download()
	return nil
}

// ExportSelected copies only a complete, hash-verified file, never a sparse cache.
// Hold the session lock so Close cannot remove the source during the copy.
func (e *Engine) ExportSelected(destination string) error {
	e.mu.RLock()
	defer e.mu.RUnlock()
	f := e.selected
	if e.closed || f == nil || f.BytesCompleted() != f.Length() {
		return errors.New("video is not fully downloaded")
	}
	reader := f.NewReader()
	defer reader.Close()
	out, err := os.OpenFile(destination, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return err
	}
	_, err = io.CopyN(out, reader, f.Length())
	closeErr := out.Close()
	if err != nil {
		os.Remove(destination)
		return err
	}
	if closeErr != nil {
		os.Remove(destination)
		return closeErr
	}
	return nil
}

func isVideo(ext string) bool {
	switch ext {
	case ".mkv", ".mp4", ".m4v", ".mov", ".avi", ".webm", ".ts":
		return true
	}
	return false
}

func (e *Engine) serve(w http.ResponseWriter, r *http.Request) {
	path := strings.TrimPrefix(r.URL.Path, "/")
	key, _, ok := strings.Cut(path, "/")
	if !ok || subtle.ConstantTimeCompare([]byte(key), []byte(e.token)) != 1 {
		http.NotFound(w, r)
		return
	}
	if r.Method != "GET" && r.Method != "HEAD" {
		w.WriteHeader(http.StatusMethodNotAllowed)
		return
	}
	e.mu.RLock()
	f := e.selected
	closed := e.closed
	e.mu.RUnlock()
	if closed || f == nil {
		http.Error(w, "Video unavailable", http.StatusServiceUnavailable)
		return
	}
	reader := f.NewReader()
	defer reader.Close()
	reader.SetContext(r.Context())
	reader.SetReadahead(8 << 20)
	// Do not call SetResponsive: only hash-verified pieces may reach the player.
	typ := mime.TypeByExtension(filepath.Ext(f.Path()))
	if typ == "" {
		typ = "application/octet-stream"
	}
	w.Header().Set("Content-Type", typ)
	w.Header().Set("Cache-Control", "no-store")
	http.ServeContent(w, r, filepath.Base(f.Path()), time.Time{}, reader)
}

func (e *Engine) Close() {
	e.mu.Lock()
	if e.closed {
		e.mu.Unlock()
		return
	}
	e.closed = true
	cl := e.client
	fixture := e.fixtureClient
	e.mu.Unlock()
	e.server.Close()
	cl.Close()
	if fixture != nil {
		fixture.Close()
	}
	// This path is a newly-created per-playback cache directory, never a user folder.
	os.RemoveAll(e.root)
}

// StartVerificationPeer is an integration-test seam. Both peer and consumer run
// inside the iPad process. It seeds caller-supplied fixture bytes over actual TCP,
// proving metadata exchange, SHA-1 verification, ranges and playback without a PC.
// It is not used by browsing/provider playback.
func (e *Engine) StartVerificationPeer(mediaPath string) error {
	data, err := os.ReadFile(mediaPath)
	if err != nil {
		return err
	}
	seedPath := filepath.Join(e.root, "verification-seed")
	if err = os.MkdirAll(seedPath, 0700); err != nil {
		return err
	}
	name := filepath.Base(mediaPath)
	if err = os.WriteFile(filepath.Join(seedPath, name), data, 0600); err != nil {
		return err
	}
	info := metainfo.Info{PieceLength: 64 << 10}
	if err = info.BuildFromFilePath(filepath.Join(seedPath, name)); err != nil {
		return err
	}
	raw, err := bencodeInfo(info)
	if err != nil {
		return err
	}
	mi := &metainfo.MetaInfo{InfoBytes: raw}
	cfg := config(seedPath)
	cfg.NoDHT = true
	cfg.DisableTrackers = true
	cfg.DisablePEX = true
	cfg.Seed = true
	cfg.AcceptPeerConnections = true
	seed, err := torrent.NewClient(cfg)
	if err != nil {
		return err
	}
	st, err := seed.AddTorrent(mi)
	if err != nil {
		seed.Close()
		return err
	}
	st.VerifyData()
	deadline := time.Now().Add(15 * time.Second)
	for st.BytesCompleted() < int64(len(data)) && time.Now().Before(deadline) {
		time.Sleep(50 * time.Millisecond)
	}
	if st.BytesCompleted() != int64(len(data)) {
		seed.Close()
		return errors.New("fixture verification timed out")
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	if e.closed || e.tor != nil {
		seed.Close()
		return errors.New("session already used")
	}
	t, err := e.client.AddMagnet(mi.Magnet(nil, &info).String())
	if err != nil {
		seed.Close()
		return err
	}
	e.tor = t
	e.fixtureClient = seed
	addr := seed.ListenAddrs()[0]
	_, port, _ := net.SplitHostPort(addr.String())
	tcpAddr, err := net.ResolveTCPAddr("tcp", "127.0.0.1:"+port)
	if err != nil {
		return err
	}
	t.AddPeers([]torrent.PeerInfo{{Addr: tcpAddr}})
	return nil
}

// Keep bencode serialization isolated from the Swift binding surface.
func bencodeInfo(info metainfo.Info) ([]byte, error) { return encodeInfo(info) }

var _ io.ReadSeeker // documented ServeContent reader requirement
