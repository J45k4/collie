// Collie's optional tailnet adapter. Only explicitly registered tsnet
// listeners accept connections. Do not enable a fallback port forwarder.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"tailscale.com/tsnet"
)

const backend = "127.0.0.1:8789"

func handler(domain string, transport http.RoundTripper) http.Handler {
	target := &url.URL{Scheme: "http", Host: backend}
	proxy := &httputil.ReverseProxy{
		Transport: transport,
		Rewrite: func(req *httputil.ProxyRequest) {
			req.SetURL(target)
			// Collie checks both Host and Origin before accepting a request.
			req.Out.Host = domain
			req.Out.Header.Del("Cookie")
			req.Out.Header.Del("Proxy-Authorization")
		},
		ErrorHandler: func(w http.ResponseWriter, _ *http.Request, _ error) {
			http.Error(w, "Collie Web is unavailable.", http.StatusBadGateway)
		},
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Strict-Transport-Security", "max-age=86400")
		if r.TLS == nil || r.TLS.ServerName != domain || (r.Host != domain && r.Host != domain+":443") ||
			r.URL.IsAbs() || r.URL.Host != "" || r.Header.Get("Upgrade") != "" {
			http.Error(w, "Invalid destination.", http.StatusMisdirectedRequest)
			return
		}
		switch r.Method {
		case "GET", "HEAD", "POST":
		default:
			http.Error(w, "Method not supported.", http.StatusMethodNotAllowed)
			return
		}
		if r.ContentLength > 65536 {
			http.Error(w, "Request too large.", http.StatusRequestEntityTooLarge)
			return
		}
		r.Body = http.MaxBytesReader(w, r.Body, 65536)
		proxy.ServeHTTP(w, r)
	})
}

func privateDir() (*os.File, error) {
	dir := os.Getenv("STATE_DIRECTORY")
	if dir == "" {
		base := os.Getenv("XDG_STATE_HOME")
		if base == "" {
			home, err := os.UserHomeDir()
			if err != nil {
				return nil, err
			}
			base = filepath.Join(home, ".local/state")
		}
		dir = filepath.Join(base, "collie-tailnet")
	}
	if !filepath.IsAbs(dir) || filepath.Base(dir) != "collie-tailnet" {
		return nil, errors.New("invalid Collie Tailscale state directory")
	}
	if err := os.MkdirAll(dir, 0700); err != nil {
		return nil, err
	}
	info, err := os.Lstat(dir)
	if err != nil || !info.IsDir() || info.Mode().Perm()&0077 != 0 || info.Sys().(*syscall.Stat_t).Uid != uint32(os.Getuid()) {
		return nil, errors.New("Collie Tailscale state must be a private directory owned by this user")
	}
	f, err := os.Open(dir)
	if err != nil {
		return nil, err
	}
	if err = syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		f.Close()
		return nil, errors.New("Collie Tailscale is already running")
	}
	return f, nil
}

func run(ctx context.Context, login bool, domain string) error {
	dir, err := privateDir()
	if err != nil {
		return err
	}
	defer dir.Close()
	node := &tsnet.Server{Dir: dir.Name(), Hostname: "collie"}
	// Login instructions belong in the explicit enrollment command only.
	if !login {
		node.UserLogf = func(string, ...any) {}
	}
	defer node.Close()
	timeout := 90 * time.Second
	if login {
		timeout = 15 * time.Minute
	}
	ready, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	status, err := node.Up(ready)
	if err != nil {
		if ctx.Err() != nil {
			return nil
		}
		if !login {
			return errors.New("Tailscale did not connect. Check the network or run collie-tailnet --login with the service stopped")
		}
		return err
	}
	assigned := strings.TrimSuffix(status.Self.DNSName, ".")
	if login {
		fmt.Println("Connected as https://" + assigned)
		return nil
	}
	if assigned != domain {
		return fmt.Errorf("assigned DNS name %q differs from configured Collie hostname", assigned)
	}
	listener, err := node.ListenTLS("tcp", ":443")
	if err != nil {
		return err
	}
	defer listener.Close()
	// No HTTP proxy environment or browser-provided address may select
	// another upstream, including for requests with an absolute URI.
	transport := &http.Transport{
		DialContext:           (&net.Dialer{Timeout: 3 * time.Second}).DialContext,
		ResponseHeaderTimeout: 30 * time.Second,
		MaxConnsPerHost:       32,
		IdleConnTimeout:       30 * time.Second,
	}
	defer transport.CloseIdleConnections()
	server := &http.Server{
		Handler: handler(domain, transport), ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout: 15 * time.Second, WriteTimeout: 45 * time.Second, IdleTimeout: 60 * time.Second,
		MaxHeaderBytes: 32768, ErrorLog: log.New(io.Discard, "", 0),
	}
	go func() { <-ctx.Done(); server.Close() }()
	log.Printf("Private Collie HTTPS ready at https://%s", domain)
	err = server.Serve(listener)
	if errors.Is(err, http.ErrServerClosed) {
		return nil
	}
	return err
}

func main() {
	login := flag.Bool("login", false, "Authorize the Collie device without serving requests")
	domain := flag.String("domain", "", "Expected full Tailscale hostname for Collie")
	flag.Parse()
	if !*login && (!strings.HasPrefix(*domain, "collie.") || !strings.HasSuffix(*domain, ".ts.net")) {
		log.Print("Set COLLIE_TAILNET_DOMAIN to Collie's full Tailscale DNS name")
		os.Exit(2)
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	if err := run(ctx, *login, *domain); err != nil {
		log.Print(err)
		os.Exit(1)
	}
}
