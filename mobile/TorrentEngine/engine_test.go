package torrentbridge

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestPeerTransferRangesAndCleanup(t *testing.T) {
	root := filepath.Join(t.TempDir(), "session")
	engine, err := NewEngine(root)
	if err != nil {
		t.Fatal(err)
	}
	defer engine.Close()
	payload := bytes.Repeat([]byte("MediaHAHA verified peer data\n"), 32000)
	fixture := filepath.Join(t.TempDir(), "fixture.mp4")
	if err = os.WriteFile(fixture, payload, 0600); err != nil {
		t.Fatal(err)
	}
	if err = engine.StartVerificationPeer(fixture); err != nil {
		t.Fatal(err)
	}
	deadline := time.Now().Add(15 * time.Second)
	for {
		var s Snapshot
		json.Unmarshal([]byte(engine.Snapshot()), &s)
		if s.Metadata {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("peer metadata timed out")
		}
		time.Sleep(50 * time.Millisecond)
	}
	url, err := engine.SelectFile(0)
	if err != nil {
		t.Fatal(err)
	}
	client := &http.Client{Timeout: 20 * time.Second}
	for _, span := range [][2]int{{0, 127}, {len(payload) - 256, len(payload) - 1}, {150000, 160000}} {
		req, _ := http.NewRequest("GET", url, nil)
		req.Header.Set("Range", fmtRange(span[0], span[1]))
		response, err := client.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		body, err := io.ReadAll(response.Body)
		response.Body.Close()
		if err != nil {
			t.Fatal(err)
		}
		if response.StatusCode != 206 || !bytes.Equal(body, payload[span[0]:span[1]+1]) {
			t.Fatalf("invalid range %v status %d", span, response.StatusCode)
		}
	}
	var s Snapshot
	json.Unmarshal([]byte(engine.Snapshot()), &s)
	if s.PeerBytes == 0 || s.Pieces == 0 {
		t.Fatalf("no verified TCP peer data: %+v", s)
	}
	// Changing/removing the secret must never expose the file.
	bad := "http://" + engine.listener.Addr().String() + "/invalid/video.mp4"
	resp, err := client.Get(bad)
	if err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	if resp.StatusCode != 404 {
		t.Fatal("unauthenticated access")
	}
	if err = engine.DownloadSelected(); err != nil {
		t.Fatal(err)
	}
	deadline = time.Now().Add(20 * time.Second)
	for {
		json.Unmarshal([]byte(engine.Snapshot()), &s)
		if s.Completed == s.Total && s.Total > 0 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("offline download timed out")
		}
		time.Sleep(50 * time.Millisecond)
	}
	saved := filepath.Join(t.TempDir(), "saved.mp4")
	if err = engine.ExportSelected(saved); err != nil {
		t.Fatal(err)
	}
	engine.Close()
	engine.Close()
	persisted, err := os.ReadFile(saved)
	if err != nil || !bytes.Equal(persisted, payload) {
		t.Fatal("offline copy did not survive cache cleanup")
	}
	if _, err = os.Stat(root); !os.IsNotExist(err) {
		t.Fatal("session cache not removed")
	}
}
func fmtRange(first, last int) string { return fmt.Sprintf("bytes=%d-%d", first, last) }
