module main

// Minimal viltrum TLS static-file server for the kTLS-on/off measurement. Serves
// /static/<file> over TLS (HTTP/1.1 and, by ALPN, HTTP/2) on :8443, from the engine's
// own TLS path — kTLS when the kernel has the tls module, mbedtls software records
// otherwise. One worker per CPU, as the entry runs.

import os
import viltrum

fn main() {
	dir := if os.args.len > 1 { os.args[1] } else { '/tmp/static' }
	cert := if os.args.len > 2 { os.args[2] } else { 'engine/testdata/tls/a.crt' }
	key := if os.args.len > 3 { os.args[3] } else { 'engine/testdata/tls/a.key' }
	mut app := viltrum.new()
	app.get('/', fn (mut c viltrum.Ctx) {
		c.text(200, 'ok')
	})
	app.static_files('/static', dir, viltrum.StaticOptions{})
	app.serve([
		viltrum.Listener{
			addr:  '127.0.0.1:8443'
			http2: true
			tls:   viltrum.TlsOptions{
				cert_file: cert
				key_file:  key
			}
		},
	]) or { panic(err) }
}
