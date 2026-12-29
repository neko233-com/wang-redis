package main

import (
	"bufio"
	"context"
	"crypto/tls"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"
)

func command(r *bufio.Reader, want ...string) error {
	l, e := r.ReadString('\n')
	if e != nil {
		return e
	}
	if l != "*"+strconv.Itoa(len(want))+"\r\n" {
		return fmt.Errorf("arity")
	}
	for _, arg := range want {
		l, e = r.ReadString('\n')
		if e != nil || l != "$"+strconv.Itoa(len(arg))+"\r\n" {
			return fmt.Errorf("arg length")
		}
		b := make([]byte, len(arg)+2)
		if _, e = io.ReadFull(r, b); e != nil || string(b) != arg+"\r\n" {
			return fmt.Errorf("arg mismatch")
		}
	}
	return nil
}
func run(bin, mode string, cfg *tls.Config) error {
	l, e := net.ListenTCP("tcp4", &net.TCPAddr{IP: net.ParseIP("127.0.0.1")})
	if e != nil {
		return e
	}
	defer l.Close()
	l.SetDeadline(time.Now().Add(3 * time.Second))
	done := make(chan error, 1)
	go func() {
		raw, e := l.AcceptTCP()
		if e != nil {
			done <- e
			return
		}
		defer raw.Close()
		raw.SetDeadline(time.Now().Add(2 * time.Second))
		c := tls.Server(raw, cfg)
		e = c.Handshake()
		if mode == "wrong_ca" || mode == "wrong_name" {
			if e == nil {
				b := make([]byte, 1)
				n, _ := c.Read(b)
				if n != 0 {
					done <- fmt.Errorf("untrusted AUTH bytes")
					return
				}
			}
			done <- nil
			return
		}
		if e != nil {
			done <- e
			return
		}
		if c.ConnectionState().NegotiatedProtocol != "" {
			done <- fmt.Errorf("unexpected ALPN")
			return
		}
		rd := bufio.NewReader(c)
		password := "synthetic-fixture-secret"
		if mode == "wrong_auth" {
			password = "wrong"
		}
		if e = command(rd, "AUTH", "fixture", password); e != nil {
			done <- e
			return
		}
		if mode == "wrong_auth" {
			fmt.Fprint(c, "-WRONGPASS synthetic-fixture-secret\r\n")
			c.Close()
			done <- nil
			return
		}
		fmt.Fprint(c, "+OK\r\n")
		if mode == "before_exec" || mode == "after_exec" {
			if e = command(rd, "MULTI"); e != nil {
				done <- e
				return
			}
			fmt.Fprint(c, "+OK\r\n")
			if e = command(rd, "SET", "fixture:x", "y"); e != nil {
				done <- e
				return
			}
			if mode == "before_exec" {
				raw.Close()
				done <- nil
				return
			}
			fmt.Fprint(c, "+QUEUED\r\n")
			if e = command(rd, "EXEC"); e != nil {
				done <- e
				return
			}
			raw.Close()
			done <- nil
			return
		}
		if e = command(rd, "PING"); e != nil {
			done <- e
			return
		}
		if mode == "malformed" {
			fmt.Fprint(c, "$4\r\nab")
		}
		raw.Close()
		done <- nil
	}()
	ca := "ca.der"
	if mode == "wrong_ca" {
		ca = "wrong.der"
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, bin, mode, l.Addr().String(), ca)
	cmd.Env = []string{"CWANG=0", "PATH="}
	out, e := cmd.CombinedOutput()
	if e != nil {
		return fmt.Errorf("%s child: %w\n%s", mode, e, out)
	}
	if !strings.Contains(string(out), "PASS "+mode) {
		return fmt.Errorf("missing receipt")
	}
	if e = <-done; e != nil {
		return fmt.Errorf("%s peer: %w", mode, e)
	}
	l.SetDeadline(time.Now().Add(80 * time.Millisecond))
	if c, e := l.AcceptTCP(); e == nil {
		c.Close()
		return fmt.Errorf("unexpected reconnect/replay")
	}
	fmt.Print(string(out))
	return nil
}
func main() {
	if len(os.Args) != 2 {
		panic("exact client required")
	}
	cert, e := tls.LoadX509KeyPair("server.pem", "server.key")
	if e != nil {
		panic(e)
	}
	cfg := &tls.Config{Certificates: []tls.Certificate{cert}, MinVersion: tls.VersionTLS13, MaxVersion: tls.VersionTLS13}
	for _, mode := range []string{"wrong_ca", "wrong_name", "wrong_auth", "lost", "malformed", "before_exec", "after_exec"} {
		if e = run(os.Args[1], mode, cfg); e != nil {
			fmt.Fprintln(os.Stderr, e)
			os.Exit(1)
		}
	}
	fmt.Println("Redis TLS synthetic 7 modes; no auth pretrust or replay")
}
