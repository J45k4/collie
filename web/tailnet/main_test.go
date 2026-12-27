package main

import (
	"crypto/tls"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const name = "collie.example.ts.net"

type roundTripFunc func(*http.Request) (*http.Response, error)

func (fn roundTripFunc) RoundTrip(r *http.Request) (*http.Response, error) {
	return fn(r)
}

func browserRequest() *http.Request {
	r := httptest.NewRequest("POST", "/api/sync", strings.NewReader("{}"))
	r.TLS = &tls.ConnectionState{ServerName: name}
	r.Host = name
	r.Header.Set("Authorization", "Bearer test")
	r.Header.Set("Origin", "https://"+name)
	r.Header.Set("X-Collie", "1")
	r.Header.Set("Content-Type", "application/json")
	return r
}

func TestProxy(t *testing.T) {
	r := browserRequest()
	r.Host += ":443"
	for _, k := range []string{"Cookie", "Proxy-Authorization", "Forwarded", "X-Forwarded-Host", "X-Forwarded-For", "X-Forwarded-Proto"} {
		r.Header.Set(k, "discard")
	}
	w := httptest.NewRecorder()
	handler(name, roundTripFunc(func(out *http.Request) (*http.Response, error) {
		if out.URL.String() != "http://127.0.0.1:8789/api/sync" || out.Host != name || out.Method != "POST" {
			t.Fatalf("unexpected upstream %s %s host %q", out.Method, out.URL, out.Host)
		}
		for _, k := range []string{"Authorization", "Origin", "X-Collie", "Content-Type"} {
			if out.Header.Get(k) != r.Header.Get(k) {
				t.Errorf("lost %s", k)
			}
		}
		for k, values := range out.Header {
			if strings.Contains(strings.Join(values, " "), "discard") {
				t.Errorf("forwarded untrusted %s", k)
			}
		}
		if b, err := io.ReadAll(out.Body); err != nil || string(b) != "{}" {
			t.Fatal("request body missing")
		}
		return &http.Response{StatusCode: 401, Header: http.Header{"Cache-Control": {"no-store"}}, Body: io.NopCloser(strings.NewReader("pair first"))}, nil
	})).ServeHTTP(w, r)
	if w.Code != 401 || w.Body.String() != "pair first" || w.Header().Get("Cache-Control") != "no-store" || w.Header().Get("Strict-Transport-Security") == "" {
		t.Fatal("lost access denial or security headers")
	}
}

func TestInvalidRequestsNeverReachBackend(t *testing.T) {
	h := handler(name, roundTripFunc(func(*http.Request) (*http.Response, error) {
		t.Error("unexpected request to backend")
		return nil, errors.New("unexpected request")
	}))
	for _, tc := range []struct {
		name   string
		change func(*http.Request)
		status int
	}{
		{"plain HTTP", func(r *http.Request) { r.TLS = nil }, 421},
		{"wrong SNI", func(r *http.Request) { r.TLS.ServerName = "other.example.ts.net" }, 421},
		{"wrong host", func(r *http.Request) { r.Host = "other.example.ts.net" }, 421},
		{"local host", func(r *http.Request) { r.Host = "127.0.0.1:8789" }, 421},
		{"other port", func(r *http.Request) { r.Host += ":8789" }, 421},
		{"absolute URI", func(r *http.Request) { r.URL.Scheme = "http"; r.URL.Host = "other.invalid" }, 421},
		{"authority", func(r *http.Request) { r.URL.Host = "other.invalid" }, 421},
		{"upgrade", func(r *http.Request) { r.Header.Set("Upgrade", "websocket") }, 421},
		{"connect", func(r *http.Request) { r.Method = "CONNECT" }, 405},
		{"large body", func(r *http.Request) { r.ContentLength = 65537 }, 413},
	} {
		t.Run(tc.name, func(t *testing.T) {
			r := browserRequest()
			tc.change(r)
			w := httptest.NewRecorder()
			h.ServeHTTP(w, r)
			if w.Code != tc.status {
				t.Fatalf("got %d, want %d", w.Code, tc.status)
			}
		})
	}
}

func TestOriginAndBackendErrors(t *testing.T) {
	r := browserRequest()
	r.Header.Set("Origin", "https://other.invalid")
	w := httptest.NewRecorder()
	handler(name, roundTripFunc(func(out *http.Request) (*http.Response, error) {
		if out.Header.Get("Origin") != "https://other.invalid" {
			t.Fatal("rewrote browser origin")
		}
		return nil, errors.New("private internal error")
	})).ServeHTTP(w, r)
	if w.Code != 502 || strings.Contains(w.Body.String(), "private internal error") {
		t.Fatal("exposed backend failure details")
	}
}

func TestStateIsolation(t *testing.T) {
	base := t.TempDir()
	t.Setenv("XDG_STATE_HOME", base)
	t.Setenv("STATE_DIRECTORY", "")
	dir, err := privateDir()
	if err != nil {
		t.Fatal(err)
	}
	defer dir.Close()
	if dir.Name() != filepath.Join(base, "collie-tailnet") {
		t.Fatal("selected wrong state directory")
	}
	if extra, err := privateDir(); err == nil {
		extra.Close()
		t.Fatal("second process could open state")
	}
	if err := dir.Close(); err != nil {
		t.Fatal(err)
	}
	t.Setenv("STATE_DIRECTORY", dir.Name())
	other, err := privateDir()
	if err != nil {
		t.Fatal("could not reopen state after stopping")
	}
	other.Close()
	if err := os.Chmod(dir.Name(), 0755); err != nil {
		t.Fatal(err)
	}
	if extra, err := privateDir(); err == nil {
		extra.Close()
		t.Fatal("accepted public directory")
	}
	link := filepath.Join(t.TempDir(), "collie-tailnet")
	if err := os.Symlink(base, link); err != nil {
		t.Fatal(err)
	}
	t.Setenv("STATE_DIRECTORY", link)
	if extra, err := privateDir(); err == nil {
		extra.Close()
		t.Fatal("accepted symbolic link")
	}
	t.Setenv("STATE_DIRECTORY", filepath.Join(base, "tailscale"))
	if extra, err := privateDir(); err == nil {
		extra.Close()
		t.Fatal("accepted non-Collie state")
	}
}
