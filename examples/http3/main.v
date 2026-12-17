module main

import viltrum

// HTTP/1.1, HTTP/2 and HTTP/3 on one port: TCP 8443 for the first two (ALPN picks),
// UDP 8443 for HTTP/3. Make a dev certificate first: bash scripts/dev-cert.sh (HTTP/3
// needs its RSA key). Serving is Linux only.
fn main() {
	mut app := viltrum.new()
	app.get('/', fn (mut c viltrum.Ctx) {
		c.text(200, 'Hello over ${c.protocol()}\n')
	})
	app.serve([
		viltrum.Listener{
			addr:  '127.0.0.1:8443'
			http2: true
			http3: true
			tls:   viltrum.TlsOptions{
				cert_file: 'certs/dev.crt'
				key_file:  'certs/dev.key'
			}
		},
	]) or { panic(err) }
}
