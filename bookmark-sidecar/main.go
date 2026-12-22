package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

type Bookmark struct {
	LibraryID int64  `json:"library_id"`
	Path      string `json:"path"`
	Time      int    `json:"time"`
	Title     string `json:"title"`
	CreatedAt int64  `json:"created_at"`
}

type BookmarksListResponse struct {
	Bookmarks []Bookmark `json:"bookmarks"`
}

type BookmarkRequest struct {
	Time  int    `json:"time"`
	Title string `json:"title"`
}

type Server struct {
	dataFile     string
	audiosiloURL string
	httpClient   *http.Client

	mu        sync.Mutex
	bookmarks []Bookmark

	authMu    sync.Mutex
	authCache map[string]time.Time
}

func main() {
	port := envOr("PORT", "8085")
	dataFile := envOr("DATA_FILE", "/data/bookmarks.json")
	audiosiloURL := strings.TrimRight(os.Getenv("AUDIOSILO_URL"), "/")

	srv := &Server{
		dataFile:     dataFile,
		audiosiloURL: audiosiloURL,
		httpClient:   &http.Client{Timeout: 5 * time.Second},
		authCache:    make(map[string]time.Time),
	}

	if err := srv.load(); err != nil {
		log.Fatalf("failed to load %s: %v", dataFile, err)
	}

	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok"))
	})
	mux.HandleFunc("GET /api/v1/me/bookmarks", srv.withAuth(srv.handleList))
	mux.HandleFunc("POST /api/v1/libraries/{id}/bookmarks", srv.withAuth(srv.handleUpsert))
	mux.HandleFunc("PATCH /api/v1/libraries/{id}/bookmarks", srv.withAuth(srv.handleUpsert))
	mux.HandleFunc("DELETE /api/v1/libraries/{id}/bookmarks", srv.withAuth(srv.handleDelete))

	log.Printf("bookmark-sidecar listening on :%s (data=%s, audiosilo=%s)", port, dataFile, audiosiloURL)
	if err := http.ListenAndServe(":"+port, mux); err != nil {
		log.Fatal(err)
	}
}

func (s *Server) withAuth(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if s.audiosiloURL == "" {
			next(w, r)
			return
		}
		auth := r.Header.Get("Authorization")
		if !strings.HasPrefix(auth, "Bearer ") || len(auth) <= len("Bearer ") {
			http.Error(w, "unauthorized", http.StatusUnauthorized)
			return
		}

		sum := sha256.Sum256([]byte(auth))
		key := hex.EncodeToString(sum[:])

		s.authMu.Lock()
		exp, ok := s.authCache[key]
		s.authMu.Unlock()

		if !ok || time.Now().After(exp) {
			req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, s.audiosiloURL+"/api/v1/libraries", nil)
			if err != nil {
				http.Error(w, "auth check failed", http.StatusBadGateway)
				return
			}
			req.Header.Set("Authorization", auth)
			resp, err := s.httpClient.Do(req)
			if err != nil {
				http.Error(w, "audiosilo unreachable", http.StatusBadGateway)
				return
			}
			_ = resp.Body.Close()
			if resp.StatusCode != http.StatusOK {
				http.Error(w, "unauthorized", http.StatusUnauthorized)
				return
			}
			s.authMu.Lock()
			s.authCache[key] = time.Now().Add(60 * time.Second)
			s.authMu.Unlock()
		}

		next(w, r)
	}
}

func (s *Server) handleList(w http.ResponseWriter, r *http.Request) {
	s.mu.Lock()
	out := make([]Bookmark, len(s.bookmarks))
	copy(out, s.bookmarks)
	s.mu.Unlock()

	writeJSON(w, http.StatusOK, BookmarksListResponse{Bookmarks: out})
}

func (s *Server) handleUpsert(w http.ResponseWriter, r *http.Request) {
	libID, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		http.Error(w, "invalid library id", http.StatusBadRequest)
		return
	}
	bookPath := r.URL.Query().Get("path")
	if bookPath == "" {
		http.Error(w, "missing path", http.StatusBadRequest)
		return
	}

	var body BookmarkRequest
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		http.Error(w, "invalid json", http.StatusBadRequest)
		return
	}

	nowMs := time.Now().UnixMilli()
	var saved Bookmark

	s.mu.Lock()
	found := false
	for i := range s.bookmarks {
		if s.bookmarks[i].LibraryID == libID && s.bookmarks[i].Path == bookPath && s.bookmarks[i].Time == body.Time {
			s.bookmarks[i].Title = body.Title
			saved = s.bookmarks[i]
			found = true
			break
		}
	}
	if !found {
		saved = Bookmark{
			LibraryID: libID,
			Path:      bookPath,
			Time:      body.Time,
			Title:     body.Title,
			CreatedAt: nowMs,
		}
		s.bookmarks = append(s.bookmarks, saved)
	}
	err = s.saveLocked()
	s.mu.Unlock()

	if err != nil {
		http.Error(w, "failed to persist", http.StatusInternalServerError)
		return
	}
	writeJSON(w, http.StatusOK, saved)
}

func (s *Server) handleDelete(w http.ResponseWriter, r *http.Request) {
	libID, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil {
		http.Error(w, "invalid library id", http.StatusBadRequest)
		return
	}
	bookPath := r.URL.Query().Get("path")
	timeVal, err := strconv.Atoi(r.URL.Query().Get("time"))
	if bookPath == "" || err != nil {
		http.Error(w, "missing path or time", http.StatusBadRequest)
		return
	}

	s.mu.Lock()
	filtered := s.bookmarks[:0]
	for _, b := range s.bookmarks {
		if b.LibraryID == libID && b.Path == bookPath && b.Time == timeVal {
			continue
		}
		filtered = append(filtered, b)
	}
	s.bookmarks = filtered
	err = s.saveLocked()
	s.mu.Unlock()

	if err != nil {
		http.Error(w, "failed to persist", http.StatusInternalServerError)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) load() error {
	data, err := os.ReadFile(s.dataFile)
	if os.IsNotExist(err) {
		s.bookmarks = []Bookmark{}
		return nil
	}
	if err != nil {
		return err
	}
	if len(data) == 0 {
		s.bookmarks = []Bookmark{}
		return nil
	}
	return json.Unmarshal(data, &s.bookmarks)
}

func (s *Server) saveLocked() error {
	if err := os.MkdirAll(filepath.Dir(s.dataFile), 0o755); err != nil {
		return err
	}
	data, err := json.MarshalIndent(s.bookmarks, "", "  ")
	if err != nil {
		return err
	}
	tmp := s.dataFile + ".tmp"
	if err := os.WriteFile(tmp, data, 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, s.dataFile)
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
