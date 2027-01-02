# Changelog

## [2.20.10](https://github.com/Tuntii/viltrum/compare/v2.20.9...v2.20.10) (2027-01-02)

### Performance Improvements

* **http2:** over kTLS a batch goes out in whole records ([7d2bb9c](https://github.com/Tuntii/viltrum/commit/7d2bb9c302d1fc72f98fea899a81863a740197f4))

## [2.20.9](https://github.com/Tuntii/viltrum/compare/v2.20.8...v2.20.9) (2027-01-02)

### Performance Improvements

* **http2:** hash header texts eight bytes at a time ([39564d3](https://github.com/Tuntii/viltrum/commit/39564d36dc68921ba73c3941638a8858ad7a92a2))
* **http2:** header loops stop at the head's end instead of checking every index ([2e5bbc4](https://github.com/Tuntii/viltrum/commit/2e5bbc44b45bf00acf80972b7efc70a6b3bd8800))
* **http2:** no index checks where the ring keeps the index in range ([ed5aae8](https://github.com/Tuntii/viltrum/commit/ed5aae8d6030f229aa23d42c5b5e300740e0d0c2))

## [2.20.8](https://github.com/Tuntii/viltrum/compare/v2.20.7...v2.20.8) (2027-01-02)

### Bug Fixes

* take the fixes V's maintainers made in vlib/viltrum ([e27284b](https://github.com/Tuntii/viltrum/commit/e27284b816adc42043e7ee4807beed65ffad3785)), closes [vlang/v#39115](https://github.com/vlang/v/issues/39115) [vlang/v#39115](https://github.com/vlang/v/issues/39115) [vlang/v#38993](https://github.com/vlang/v/issues/38993) [vlang/v#38996](https://github.com/vlang/v/issues/38996) [vlang/v#39513](https://github.com/vlang/v/issues/39513)

## [2.20.7](https://github.com/Tuntii/viltrum/compare/v2.20.6...v2.20.7) (2026-12-30)

### Bug Fixes

* **engine:** connections that wait in turn share buffers again ([0a86010](https://github.com/Tuntii/viltrum/commit/0a860107256e21ebd5a965f5ac6a7e7055e2cca1))

## [2.20.6](https://github.com/Tuntii/viltrum/compare/v2.20.5...v2.20.6) (2026-12-30)

### Performance Improvements

* **engine:** an open connection that waits costs 128 bytes, not 384 ([9c2c03d](https://github.com/Tuntii/viltrum/commit/9c2c03dc0af56f2404a1b8e53c0c5757e56441ee))
* **engine:** fewer cold cache lines for a request that wakes a worker ([73d8fe3](https://github.com/Tuntii/viltrum/commit/73d8fe302889ce4c51d44712c73c79e39ae6b324))

## [2.20.5](https://github.com/Tuntii/viltrum/compare/v2.20.4...v2.20.5) (2026-12-29)

### Bug Fixes

* **engine:** leave no text or round key on the stack after AES-GCM ([063cea9](https://github.com/Tuntii/viltrum/commit/063cea956f86c3d2bc8ff82d00e2565a39a6c1e8))
* **jsonenc:** build with -prod on today's V master ([1b6e1ee](https://github.com/Tuntii/viltrum/commit/1b6e1eec152632bd2a12b6022268e1e685b8cb96))

### Performance Improvements

* **engine:** AES-GCM an eighth faster ([b4fde6d](https://github.com/Tuntii/viltrum/commit/b4fde6d3ac7d7f3a048da18f3529065f3498fdd3))
* **jsonenc:** carry the write position instead of storing it per byte ([4d1f340](https://github.com/Tuntii/viltrum/commit/4d1f340c9ae3732c8088160bd05d0d27489a53a8))
* **jsonenc:** scan and copy a short string in one step ([9eb7d11](https://github.com/Tuntii/viltrum/commit/9eb7d117bae89e6bedb27398105338a17c0c8541))

## [2.20.4](https://github.com/Tuntii/viltrum/compare/v2.20.3...v2.20.4) (2026-12-28)

### Bug Fixes

* **jsondoc:** a document holds its own copy of its strings ([a72d80a](https://github.com/Tuntii/viltrum/commit/a72d80ae063b2fa4927b217d527f5009b46a6d3c))

### Performance Improvements

* **httparena:** viltrum-engine rewrites json bodies in one pass ([97dd1ec](https://github.com/Tuntii/viltrum/commit/97dd1ec6a4f4ecf5e22701ca552fa429f9d59ba4))

## [2.20.3](https://github.com/Tuntii/viltrum/compare/v2.20.2...v2.20.3) (2026-12-28)

### Bug Fixes

* **http1:** refuse a multipart boundary RFC 2046 does not allow ([f9da6b8](https://github.com/Tuntii/viltrum/commit/f9da6b815791f6e115cd944e0444b00b07dcecb9))

## [2.20.2](https://github.com/Tuntii/viltrum/compare/v2.20.1...v2.20.2) (2026-12-28)

### Performance Improvements

* **engine:** sign RSA handshakes by rows on CPUs with ADX ([45c8777](https://github.com/Tuntii/viltrum/commit/45c877729ec2fca0b0846c0740fa6510198a00bf))

## [2.20.1](https://github.com/Tuntii/viltrum/compare/v2.20.0...v2.20.1) (2026-12-28)

### Performance Improvements

* **engine:** wait without a timeout, and tick once a second ([0a434b2](https://github.com/Tuntii/viltrum/commit/0a434b2d48bea601aa311c98d625e7c304bd9e9a))

## [2.20.0](https://github.com/Tuntii/viltrum/compare/v2.19.0...v2.20.0) (2026-12-28)

### Features

* V 0.5.3 is the oldest supported compiler ([213beca](https://github.com/Tuntii/viltrum/commit/213beca20c6e567cc6471471c82d5d1f6986d13d))

## [2.19.0](https://github.com/Tuntii/viltrum/compare/v2.18.2...v2.19.0) (2026-12-28)

### Features

* **pg:** TLS to Postgres and Redis ([cf499f7](https://github.com/Tuntii/viltrum/commit/cf499f7a9e506a97018277bdadada3397983f62b))

### Bug Fixes

* **pg:** build on V master, which refuses a nil returned from a plain function ([c3c82dc](https://github.com/Tuntii/viltrum/commit/c3c82dc8c971b4f8644b12192706284367eaca45))

## [2.18.2](https://github.com/Tuntii/viltrum/compare/v2.18.1...v2.18.2) (2026-12-26)

### Bug Fixes

* **http1:** a Content-Length past i64 is 400 however the request arrives ([e0c6dd1](https://github.com/Tuntii/viltrum/commit/e0c6dd1a067cde8495453c3fd785f5789cd165f1)), closes [vlang/v#36307](https://github.com/vlang/v/issues/36307)

## [2.18.1](https://github.com/Tuntii/viltrum/compare/v2.18.0...v2.18.1) (2026-12-23)

### Performance Improvements

* **tls:** one send per kTLS write where a packet holds no whole record ([898b43d](https://github.com/Tuntii/viltrum/commit/898b43dbf0738e5496947b2564c6a9723b5ae148))

## [2.18.0](https://github.com/Tuntii/viltrum/compare/v2.17.0...v2.18.0) (2026-12-23)

### Features

* **engine:** log the TLS record path (kernel kTLS or mbedtls) at startup ([7b93d97](https://github.com/Tuntii/viltrum/commit/7b93d970e814e17c424a02d9a1cae7e945a00fd3))
* **jsondoc:** bound an object decoded into a map to 252 keys ([b839219](https://github.com/Tuntii/viltrum/commit/b83921940fc9dfa47fba3ab4971e78d24595c62a))

### Bug Fixes

* build with -prod on V 0.5.3 and later, and allocate nothing per query there ([#257](https://github.com/Tuntii/viltrum/issues/257)) ([a2bf26a](https://github.com/Tuntii/viltrum/commit/a2bf26a88820adcfefce99a31331d3fbcebcd591))
* **engine:** harden the HTTP/3 and QUIC parsers against malformed input ([8e7c95c](https://github.com/Tuntii/viltrum/commit/8e7c95c50620956a23cbc88d27533bf04b4130a0))
* let the linker drop the mbedtls code an app does not use ([#258](https://github.com/Tuntii/viltrum/issues/258)) ([8c829e0](https://github.com/Tuntii/viltrum/commit/8c829e0c887c21d6dfd839f775b48ac3b1350eb0))

### Performance Improvements

* **engine:** an open connection costs 282 bytes less on V 0.5.3, 145 on 0.5.2 ([#260](https://github.com/Tuntii/viltrum/issues/260)) ([9fc1718](https://github.com/Tuntii/viltrum/commit/9fc1718b7cf777e9925468607c2704e30cc41d84))
* **templates:** escape 16 bytes a turn, and write a page's text inline ([#262](https://github.com/Tuntii/viltrum/issues/262)) ([bfc6ac3](https://github.com/Tuntii/viltrum/commit/bfc6ac3b704b47a96ef1fa20ad69c95587f3ad81))

## [2.17.0](https://github.com/Tuntii/viltrum/compare/v2.16.4...v2.17.0) (2026-12-22)

### Features

* **client:** https:// upstreams for c.fetch, certificates always checked ([#255](https://github.com/Tuntii/viltrum/issues/255)) ([c2578c7](https://github.com/Tuntii/viltrum/commit/c2578c7c433fecb477fa637b8bfc5e0462f4ca17))

## [2.16.4](https://github.com/Tuntii/viltrum/compare/v2.16.3...v2.16.4) (2026-12-22)

### Performance Improvements

* **engine:** a held connection costs less memory and fewer cache misses ([#252](https://github.com/Tuntii/viltrum/issues/252)) ([1666000](https://github.com/Tuntii/viltrum/commit/166600072f87c186b9633e45c009f12151dfa405))
* **engine:** cheaper at low rates: pin only busy workers, send() for one or two responses ([#251](https://github.com/Tuntii/viltrum/issues/251)) ([f109286](https://github.com/Tuntii/viltrum/commit/f109286228c3a48984356811d3ec1f82cb55341e)), closes [#216](https://github.com/Tuntii/viltrum/issues/216)
* **static:** files of 64 to 256 KB go out of memory over HTTP/2 ([#253](https://github.com/Tuntii/viltrum/issues/253)) ([2192318](https://github.com/Tuntii/viltrum/commit/21923181a484c36b5194641d15546ddb874fb062))
* **static:** the static requests of one read share a stat ([#254](https://github.com/Tuntii/viltrum/issues/254)) ([c3d9bf7](https://github.com/Tuntii/viltrum/commit/c3d9bf7507cecdec01845e41d3a1e667f41fe35a))

## [2.16.3](https://github.com/Tuntii/viltrum/compare/v2.16.2...v2.16.3) (2026-12-22)

## [2.16.2](https://github.com/Tuntii/viltrum/compare/v2.16.1...v2.16.2) (2026-12-21)

### Performance Improvements

* **http1:** parse request heads without a Result on the hot path ([#247](https://github.com/Tuntii/viltrum/issues/247)) ([de31c59](https://github.com/Tuntii/viltrum/commit/de31c59888bea92fd1b32142fcead4225f50d63a))

## [2.16.1](https://github.com/Tuntii/viltrum/compare/v2.16.0...v2.16.1) (2026-12-21)

### Performance Improvements

* **static:** serve a precompressed copy on one stat, frame cached files from the cache ([#248](https://github.com/Tuntii/viltrum/issues/248)) ([c012583](https://github.com/Tuntii/viltrum/commit/c0125839e379e4483a34ebc80daed80b8f22673e))

## [2.16.0](https://github.com/Tuntii/viltrum/compare/v2.15.6...v2.16.0) (2026-12-21)

### Features

* **tls:** own TLS 1.3 stack as an option, and a viltrum-engine HttpArena entry ([#250](https://github.com/Tuntii/viltrum/issues/250)) ([2460c71](https://github.com/Tuntii/viltrum/commit/2460c715b87395eb33b245883210e24732cc69dd))

## [2.15.6](https://github.com/Tuntii/viltrum/compare/v2.15.5...v2.15.6) (2026-12-20)

### Performance Improvements

* **engine:** reach TLS and HTTP/3 through a protocol table ([#246](https://github.com/Tuntii/viltrum/issues/246)) ([a351a78](https://github.com/Tuntii/viltrum/commit/a351a7801c8c8ee811e07022d909216de71ad3c5))

## [2.15.5](https://github.com/Tuntii/viltrum/compare/v2.15.4...v2.15.5) (2026-12-20)

### Bug Fixes

* **driver:** a driver may keep its io, and resumes from tick do not wait for the next event ([#244](https://github.com/Tuntii/viltrum/issues/244)) ([b101187](https://github.com/Tuntii/viltrum/commit/b1011871d562acff88220529fd6c309065b0e45d))

## [2.15.4](https://github.com/Tuntii/viltrum/compare/v2.15.3...v2.15.4) (2026-12-20)

### Performance Improvements

* jsondoc keeps parsed floats as the decimals they were read as ([#241](https://github.com/Tuntii/viltrum/issues/241)) ([4685465](https://github.com/Tuntii/viltrum/commit/4685465d44701e7697e01144ab678471937b4da6))

## [2.15.3](https://github.com/Tuntii/viltrum/compare/v2.15.2...v2.15.3) (2026-12-20)

### Performance Improvements

* json profile runs 28% fewer instructions per request (floats without libc, SSE2 scan, stack writer) ([#239](https://github.com/Tuntii/viltrum/issues/239)) ([96febf9](https://github.com/Tuntii/viltrum/commit/96febf91149c7bde65c3599bf14131f72e018a2f))

## [2.15.2](https://github.com/Tuntii/viltrum/compare/v2.15.1...v2.15.2) (2026-12-19)

### Performance Improvements

* json-comp path runs 11% fewer instructions per request (deflate, jsonenc) ([#237](https://github.com/Tuntii/viltrum/issues/237)) ([934a13b](https://github.com/Tuntii/viltrum/commit/934a13bd865379439a48652095cabfed762097f1))

## [2.15.1](https://github.com/Tuntii/viltrum/compare/v2.15.0...v2.15.1) (2026-12-19)

### Bug Fixes

* **engine:** io.watch and io.unwatch ignore an fd below 0 instead of panicking ([#234](https://github.com/Tuntii/viltrum/issues/234)) ([c0478f7](https://github.com/Tuntii/viltrum/commit/c0478f74ead8003287a528c155117e15a540538e))

## [2.15.0](https://github.com/Tuntii/viltrum/compare/v2.14.0...v2.15.0) (2026-12-19)

### Features

* **tls:** kTLS sessions rekey (TLS 1.3 KeyUpdate) instead of ending ([#229](https://github.com/Tuntii/viltrum/issues/229)) ([37f5fad](https://github.com/Tuntii/viltrum/commit/37f5fade19f695854731ea2b8452bcfbe341a988))

## [2.14.0](https://github.com/Tuntii/viltrum/compare/v2.13.1...v2.14.0) (2026-12-19)

### Features

* **client:** resolve an upstream's host again after a connection to it failed ([#228](https://github.com/Tuntii/viltrum/issues/228)) ([fb2f04b](https://github.com/Tuntii/viltrum/commit/fb2f04b0919dea642bd08a702ecb40ab4e113931))

## [2.13.1](https://github.com/Tuntii/viltrum/compare/v2.13.0...v2.13.1) (2026-12-19)

### Bug Fixes

* **engine:** a driver's close may call watch and wake_at without a panic at shutdown ([#230](https://github.com/Tuntii/viltrum/issues/230)) ([c9751f3](https://github.com/Tuntii/viltrum/commit/c9751f3cf2c186e28dd97403dd4fbf0867d1aafb))

## [2.13.0](https://github.com/Tuntii/viltrum/compare/v2.12.1...v2.13.0) (2026-12-19)

### Features

* **db:** resolve Postgres and Redis hosts again when a connection is lost ([#225](https://github.com/Tuntii/viltrum/issues/225)) ([1703bcb](https://github.com/Tuntii/viltrum/commit/1703bcb472f1d07a42d2587f49c5ff52ba672760))

## [2.12.1](https://github.com/Tuntii/viltrum/compare/v2.12.0...v2.12.1) (2026-12-19)

### Bug Fixes

* **engine:** wake_at from a driver factory, server_options keeps drivers, V master build, VILTRUM_NO_KTLS=0 ([#226](https://github.com/Tuntii/viltrum/issues/226)) ([376cfc3](https://github.com/Tuntii/viltrum/commit/376cfc3a4638900a638525d452993a3ac7d8bc45))

## [2.12.0](https://github.com/Tuntii/viltrum/compare/v2.11.1...v2.12.0) (2026-12-18)

### Features

* **tls:** mbedtls handshakes with kTLS records; HttpArena entry on libpq ([#222](https://github.com/Tuntii/viltrum/issues/222)) ([e89cb89](https://github.com/Tuntii/viltrum/commit/e89cb895162d5a29b6029b924bcc7ee5718df8ef))

## [2.11.1](https://github.com/Tuntii/viltrum/compare/v2.11.0...v2.11.1) (2026-12-17)

### Performance Improvements

* **engine:** pin workers, answer timers inside long turns, poll when busy ([#216](https://github.com/Tuntii/viltrum/issues/216)) ([737afd2](https://github.com/Tuntii/viltrum/commit/737afd24adfca063a82114f67af6819fa2506a37))

## [2.11.0](https://github.com/Tuntii/viltrum/compare/v2.10.0...v2.11.0) (2026-12-17)

### Features

* c.protocol() tells HTTP/1.x, HTTP/2 and HTTP/3 requests apart; examples/http3 ([#220](https://github.com/Tuntii/viltrum/issues/220)) ([dd09458](https://github.com/Tuntii/viltrum/commit/dd0945838435e2e0b95dd96f49cd120c16d5245c)), closes [#165](https://github.com/Tuntii/viltrum/issues/165)

## [2.10.0](https://github.com/Tuntii/viltrum/compare/v2.9.4...v2.10.0) (2026-12-17)

### Features

* **jsondoc:** set, add and remove members and array elements ([#218](https://github.com/Tuntii/viltrum/issues/218)) ([1cd56db](https://github.com/Tuntii/viltrum/commit/1cd56db6bf24b7accd98150bd225d03ad585c7ab))

## [2.9.4](https://github.com/Tuntii/viltrum/compare/v2.9.3...v2.9.4) (2026-12-17)

### Bug Fixes

* bring V's vlib/viltrum fixes back to the repo; vlib-sync keeps V's own changes ([#219](https://github.com/Tuntii/viltrum/issues/219)) ([7e8c75e](https://github.com/Tuntii/viltrum/commit/7e8c75e65c37198229dd75ba3b1a472e99ddb837)), closes [vlang/v#34111](https://github.com/vlang/v/issues/34111)

## [2.9.3](https://github.com/Tuntii/viltrum/compare/v2.9.2...v2.9.3) (2026-12-16)

### Performance Improvements

* **h2:** grow the GC heap ahead of HTTP/2 connections ([#213](https://github.com/Tuntii/viltrum/issues/213)) ([712dcd1](https://github.com/Tuntii/viltrum/commit/712dcd1266b072578226059d12739fa62e8b5f2f))
* **h3:** spread QUIC connections evenly over workers ([#214](https://github.com/Tuntii/viltrum/issues/214)) ([35c3045](https://github.com/Tuntii/viltrum/commit/35c304529146c5d23bbefc9ffad2b24a17767137))

## [2.9.2](https://github.com/Tuntii/viltrum/compare/v2.9.1...v2.9.2) (2026-12-15)

### Performance Improvements

* **h3:** Huffman-code QPACK literals and send text/plain; charset=utf-8 as its static entry ([#215](https://github.com/Tuntii/viltrum/issues/215)) ([cde4a42](https://github.com/Tuntii/viltrum/commit/cde4a42cb3f3f50485ea218926c52cf7bd82c855))

## [2.9.1](https://github.com/Tuntii/viltrum/compare/v2.9.0...v2.9.1) (2026-12-15)

### Performance Improvements

* **h3:** QPACK dynamic table for content-type and Date in response heads ([#211](https://github.com/Tuntii/viltrum/issues/211)) ([5573b51](https://github.com/Tuntii/viltrum/commit/5573b51bde34c7413376d510056f669cb7aa6052))

## [2.9.0](https://github.com/Tuntii/viltrum/compare/v2.8.0...v2.9.0) (2026-12-14)

### Features

* request_id middleware reuses or generates X-Request-Id ([#209](https://github.com/Tuntii/viltrum/issues/209)) ([c63a630](https://github.com/Tuntii/viltrum/commit/c63a630f8cb3d2d1e6c1d21bec68e3f0f24beba4))

## [2.8.0](https://github.com/Tuntii/viltrum/compare/v2.7.0...v2.8.0) (2026-12-14)

### Features

* cors_with takes methods, headers, credentials and several origins ([#206](https://github.com/Tuntii/viltrum/issues/206)) ([70dd15b](https://github.com/Tuntii/viltrum/commit/70dd15b5d21cba37115c57a70e61025a0b314c4b))

## [2.7.0](https://github.com/Tuntii/viltrum/compare/v2.6.0...v2.7.0) (2026-12-14)

### Features

* c.set_local and c.local pass values from middleware to handlers ([#203](https://github.com/Tuntii/viltrum/issues/203)) ([618e456](https://github.com/Tuntii/viltrum/commit/618e456a5ee62c49db60c5d79b8de1f9ffde3d11))

## [2.6.0](https://github.com/Tuntii/viltrum/compare/v2.5.5...v2.6.0) (2026-12-14)

### Features

* typed input with c.read_json, read_query, read_form and read_params ([#202](https://github.com/Tuntii/viltrum/issues/202)) ([a356281](https://github.com/Tuntii/viltrum/commit/a356281c045472f9b726a1f13236abe5ddbaf537))

## [2.5.5](https://github.com/Tuntii/viltrum/compare/v2.5.4...v2.5.5) (2026-12-13)

### Performance Improvements

* **engine:** 1 ns timer slack so deferred responses are not woken up to 50 us late ([#197](https://github.com/Tuntii/viltrum/issues/197)) ([ba02933](https://github.com/Tuntii/viltrum/commit/ba02933ad8aad61f57b47108d23f8cc6ceb1b854))

## [2.5.4](https://github.com/Tuntii/viltrum/compare/v2.5.3...v2.5.4) (2026-12-13)

### Performance Improvements

* **jsonenc:** inline the field key's fast path ([#200](https://github.com/Tuntii/viltrum/issues/200)) ([de4cf76](https://github.com/Tuntii/viltrum/commit/de4cf7621b9dc2e170490913b75b809ed1cc54ba))

## [2.5.3](https://github.com/Tuntii/viltrum/compare/v2.5.2...v2.5.3) (2026-12-13)

### Performance Improvements

* **json:** scan strings for escapes eight bytes at a time ([#198](https://github.com/Tuntii/viltrum/issues/198)) ([0ec5a83](https://github.com/Tuntii/viltrum/commit/0ec5a835d22eac94c8b5a1a24ee6754a56ce2428))

## [2.5.2](https://github.com/Tuntii/viltrum/compare/v2.5.1...v2.5.2) (2026-12-13)

### Bug Fixes

* **http1:** refuse a Content-Length past 2^30 on the fast path instead of wrapping it ([#199](https://github.com/Tuntii/viltrum/issues/199)) ([9cae318](https://github.com/Tuntii/viltrum/commit/9cae3181d43d7397fcaf36d75632e7ecb3ae06a1)), closes [vlang/v#34097](https://github.com/vlang/v/issues/34097)

## [2.5.1](https://github.com/Tuntii/viltrum/compare/v2.5.0...v2.5.1) (2026-12-13)

### Performance Improvements

* **http1:** SSE2 and fast-path header parsing, fused parse_head_fast ([#193](https://github.com/Tuntii/viltrum/issues/193)) ([6d66afc](https://github.com/Tuntii/viltrum/commit/6d66afc766b86f00847809cea00902850d683cac))

## [2.5.0](https://github.com/Tuntii/viltrum/compare/v2.4.0...v2.5.0) (2026-12-12)

### Features

* **json:** c.body_json parses JSON of any shape into a per-worker document ([#194](https://github.com/Tuntii/viltrum/issues/194)) ([ac2fd1b](https://github.com/Tuntii/viltrum/commit/ac2fd1bba800168456ab8787a0c161cc13e5d67b))

## [2.4.0](https://github.com/Tuntii/viltrum/compare/v2.3.0...v2.4.0) (2026-12-09)

### Features

* **json:** @[raw] string fields are written as the JSON text they hold ([#188](https://github.com/Tuntii/viltrum/issues/188)) ([12543ad](https://github.com/Tuntii/viltrum/commit/12543ad8d18ef6770242c7fdbaa11222d490567c))
* **redis:** c.redis sends Redis commands on the workers' database pools ([#182](https://github.com/Tuntii/viltrum/issues/182)) ([cfacbb2](https://github.com/Tuntii/viltrum/commit/cfacbb22c90cd6a2bbf4f4d39bcd9db2c3ee9ca1)), closes [#180](https://github.com/Tuntii/viltrum/issues/180)

### Performance Improvements

* **engine:** grow the GC heap when collections come more than 10 a second ([#187](https://github.com/Tuntii/viltrum/issues/187)) ([63c6a37](https://github.com/Tuntii/viltrum/commit/63c6a378d40eab7010bca351e5ce7353ae07ba12))
* **engine:** HTTP/1.1 connections with large responses reuse grown write buffers ([#183](https://github.com/Tuntii/viltrum/issues/183)) ([e4c0a17](https://github.com/Tuntii/viltrum/commit/e4c0a1736dceb244b0d3e3db57372a2c87580f61))

## [2.3.0](https://github.com/Tuntii/viltrum/compare/v2.2.1...v2.3.0) (2026-12-08)

### Features

* **driver:** app.driver runs your own async client on the workers ([#169](https://github.com/Tuntii/viltrum/issues/169)) ([51a79d7](https://github.com/Tuntii/viltrum/commit/51a79d798b0b4070aa3ab3de4bc4ce7a48699625)), closes [#172](https://github.com/Tuntii/viltrum/issues/172)

## [2.2.1](https://github.com/Tuntii/viltrum/compare/v2.2.0...v2.2.1) (2026-12-07)

### Bug Fixes

* **jsonenc:** build on V master again: field_attrs returns a struct ([#177](https://github.com/Tuntii/viltrum/issues/177)) ([554d024](https://github.com/Tuntii/viltrum/commit/554d024f49a7ed78631ba558da66772c3dcc0821))

## [2.2.0](https://github.com/Tuntii/viltrum/compare/v2.1.1...v2.2.0) (2026-12-07)

### Features

* **pg:** Postgres client on the workers: app.postgres, app.prepare, c.db_query ([#174](https://github.com/Tuntii/viltrum/issues/174)) ([63256de](https://github.com/Tuntii/viltrum/commit/63256de6268022018f26687abc262afeb69294cf))

## [2.1.1](https://github.com/Tuntii/viltrum/compare/v2.1.0...v2.1.1) (2026-12-07)

### Bug Fixes

* **h2:** h2_only listeners refuse anything but the HTTP/2 preface ([#173](https://github.com/Tuntii/viltrum/issues/173)) ([be69c44](https://github.com/Tuntii/viltrum/commit/be69c441b519fa8e6529f9f193e87a2087860ef0))

## [2.1.0](https://github.com/Tuntii/viltrum/compare/v2.0.3...v2.1.0) (2026-12-04)

### Features

* **grpc:** protobuf messages as V structs, c.grpc_read and c.grpc_reply ([#171](https://github.com/Tuntii/viltrum/issues/171)) ([86bfae6](https://github.com/Tuntii/viltrum/commit/86bfae65e3b643eaae29a2adb0844f63c39c6f86))

## [2.0.3](https://github.com/Tuntii/viltrum/compare/v2.0.2...v2.0.3) (2026-12-04)

### Performance Improvements

* **engine:** send a turn's cleartext responses in one io_uring_enter ([#160](https://github.com/Tuntii/viltrum/issues/160)) ([7a40a0c](https://github.com/Tuntii/viltrum/commit/7a40a0cf4bd0f339a14822f4b3c4130c5046a910))

## [2.0.2](https://github.com/Tuntii/viltrum/compare/v2.0.1...v2.0.2) (2026-12-04)

### Performance Improvements

* **http1:** scan the request head in fewer passes, 5.0K -> 4.0K Ir a request ([#159](https://github.com/Tuntii/viltrum/issues/159)) ([06d3095](https://github.com/Tuntii/viltrum/commit/06d3095a250481b573529cb5e54dbc41fb34c32e))

## [2.0.1](https://github.com/Tuntii/viltrum/compare/v2.0.0...v2.0.1) (2026-12-03)

### Performance Improvements

* **tls:** 4.2 KB -> 1.75 KB per held TLS connection ([#157](https://github.com/Tuntii/viltrum/issues/157)) ([9f6d6b5](https://github.com/Tuntii/viltrum/commit/9f6d6b59748f7a4bfbe3c3ba36324822ca6235f8))

## [2.0.0](https://github.com/Tuntii/viltrum/compare/v1.18.7...v2.0.0) (2026-12-03)

### ⚠ BREAKING CHANGES

* Listener has a new http3 field, so a positional Listener{...} literal no longer compiles; name the fields (Listener{ addr: ..., http2: true }).

### Features

* **h2:** trailer fields (gRPC unary); small request bodies no longer refused past 16 streams ([#150](https://github.com/Tuntii/viltrum/issues/150)) ([5c530df](https://github.com/Tuntii/viltrum/commit/5c530df5333da8715de54907e371155ce204a298))
* **http1:** template engine; faster fortunes and async-db ([#154](https://github.com/Tuntii/viltrum/issues/154)) ([5ed0329](https://github.com/Tuntii/viltrum/commit/5ed0329774f7c5ea5fd92ec3de0eb5e30a577c63))
* **http3:** QUIC transport, QPACK and HTTP/3 on the workers ([#152](https://github.com/Tuntii/viltrum/issues/152)) ([6b0bcc5](https://github.com/Tuntii/viltrum/commit/6b0bcc5711d0f1ec4b05ac19414bc1250f1f5831))
* **quic:** QUIC v1 packet protection (RFC 9001), first phase of HTTP/3 ([#151](https://github.com/Tuntii/viltrum/issues/151)) ([5fee4e5](https://github.com/Tuntii/viltrum/commit/5fee4e5f7e1373c6a1d46cc5d94c7bd42b88de6f))
* viltrum 2.0: HTTP/3, gRPC unary, templates ([#155](https://github.com/Tuntii/viltrum/issues/155)) ([52cd944](https://github.com/Tuntii/viltrum/commit/52cd9446494ea9b4ddedccb487fe89aaf7367256))

### Performance Improvements

* **http2:** HPACK encoder finds fields by hash ([#153](https://github.com/Tuntii/viltrum/issues/153)) ([da66e86](https://github.com/Tuntii/viltrum/commit/da66e8651ea497948976d540bf79bbddaaf18f1a))

## [1.18.7](https://github.com/Tuntii/viltrum/compare/v1.18.6...v1.18.7) (2026-11-29)

### Bug Fixes

* **http1:** name the context struct Context so c.json works on V master ([#148](https://github.com/Tuntii/viltrum/issues/148)) ([#149](https://github.com/Tuntii/viltrum/issues/149)) ([caae345](https://github.com/Tuntii/viltrum/commit/caae345fb3134f62243f15a1d6f9ca565e4401cd)), closes [vlang/v#32402](https://github.com/vlang/v/issues/32402)

## [1.18.6](https://github.com/Tuntii/viltrum/compare/v1.18.5...v1.18.6) (2026-11-26)

### Bug Fixes

* **engine:** grow the GC heap ahead of pooled connections ([#146](https://github.com/Tuntii/viltrum/issues/146)) ([5abec2f](https://github.com/Tuntii/viltrum/commit/5abec2ff998a674d8f7628bd0d4645fa9ab8a164))

## [1.18.5](https://github.com/Tuntii/viltrum/compare/v1.18.4...v1.18.5) (2026-11-25)

### Performance Improvements

* **tls:** send the hs13 server flight from the worker's buffer ([#143](https://github.com/Tuntii/viltrum/issues/143)) ([aff749f](https://github.com/Tuntii/viltrum/commit/aff749f562c51be99ace7a29716b20bd14237401))

## [1.18.4](https://github.com/Tuntii/viltrum/compare/v1.18.3...v1.18.4) (2026-11-24)

### Performance Improvements

* **h2:** parse a remembered request head once per connection ([#142](https://github.com/Tuntii/viltrum/issues/142)) ([39f9ba7](https://github.com/Tuntii/viltrum/commit/39f9ba713308ecb97763b9fa8d3d03f6fb47e058))

## [1.18.3](https://github.com/Tuntii/viltrum/compare/v1.18.2...v1.18.3) (2026-11-24)

### Performance Improvements

* **h2:** replay header blocks the tables would encode and decode the same way ([#139](https://github.com/Tuntii/viltrum/issues/139)) ([0e57a4e](https://github.com/Tuntii/viltrum/commit/0e57a4e2c95f7f64a224b6b64e6a10409a2cb29d))
* **http1:** measure DEFLATE matches a word at a time, read dist_sym directly ([#138](https://github.com/Tuntii/viltrum/issues/138)) ([e005656](https://github.com/Tuntii/viltrum/commit/e005656efe24ccad0cb47d9701cb28cf09f2ee95))

## [1.18.2](https://github.com/Tuntii/viltrum/compare/v1.18.1...v1.18.2) (2026-11-20)

### Bug Fixes

* pass Http11Probe and survive HttpArena's resilience floods ([#136](https://github.com/Tuntii/viltrum/issues/136)) ([9db6a04](https://github.com/Tuntii/viltrum/commit/9db6a048689590b6fc2ae04b926710f754e24017))

## [1.18.1](https://github.com/Tuntii/viltrum/compare/v1.18.0...v1.18.1) (2026-11-16)

### Bug Fixes

* **examples:** reject todo ids above max_i32 instead of wrapping them ([#134](https://github.com/Tuntii/viltrum/issues/134)) ([4c2187d](https://github.com/Tuntii/viltrum/commit/4c2187dc3f1705131b4cddbc9967eb925a36b4f0))

## [1.18.0](https://github.com/Tuntii/viltrum/compare/v1.17.0...v1.18.0) (2026-11-16)

### Features

* **examples:** add todo_api, a CRUD JSON example with handler tests ([#131](https://github.com/Tuntii/viltrum/issues/131)) ([0bfba3f](https://github.com/Tuntii/viltrum/commit/0bfba3fbe8172d6e564b533035ec001d5e7540c0))

## [1.17.0](https://github.com/Tuntii/viltrum/compare/v1.16.1...v1.17.0) (2026-11-11)

### Features

* add HttpArena async-db, static-tls and gateway-64 ([33d6612](https://github.com/Tuntii/viltrum/commit/33d6612d8e7d3f3ed3c8cad1da4aa7aec7372e78))
* **httparena:** our own Postgres client for async-db, no libpq ([0db5d65](https://github.com/Tuntii/viltrum/commit/0db5d65cde58cf9189f3070aa9a3198ce1142793))

## [1.16.1](https://github.com/Tuntii/viltrum/compare/v1.16.0...v1.16.1) (2026-11-11)

### Bug Fixes

* **client:** drop framing headers passed to fetch_header, refuse a response after after()/fetch() ([0153f55](https://github.com/Tuntii/viltrum/commit/0153f55fdf416e5b542b3558733ceebc8b673a2a))
* **client:** end early, oversized, repeated-1xx and ambiguously framed replies ([b92ec87](https://github.com/Tuntii/viltrum/commit/b92ec879fc76938f264447a1eb77f12946d8ff0f))
* **h2:** count a reset stream's deferred work against the stream limit; bound the fetch queue in bytes ([fecdf85](https://github.com/Tuntii/viltrum/commit/fecdf85ad4fcbf4d1f9d70ed5d2ff070ca2612c0))

## [1.16.0](https://github.com/Tuntii/viltrum/compare/v1.15.4...v1.16.0) (2026-11-11)

### Features

* **client:** call upstream HTTP services from handlers with c.fetch ([74d0142](https://github.com/Tuntii/viltrum/commit/74d0142b68892ea1c26731d22f7361360602524f))

### Performance Improvements

* **client:** call kick only when fetches wait to start ([acb27f3](https://github.com/Tuntii/viltrum/commit/acb27f33cbe3f9daacb6947ff775efab9ed7963a))

## [1.15.4](https://github.com/Tuntii/viltrum/compare/v1.15.3...v1.15.4) (2026-11-03)

### Performance Improvements

* **http1:** append into spare capacity without push_many ([dea4d27](https://github.com/Tuntii/viltrum/commit/dea4d2756594ff1efbb982525611b5f713fe34e4))
* **ws:** drop the ASCII pre-pass, it saved 3 Ir ([96e2492](https://github.com/Tuntii/viltrum/commit/96e2492dfead18d7092d763516a2eed0291cb494))
* **ws:** write small frames in one copy, check ASCII text in one pass ([ec9d261](https://github.com/Tuntii/viltrum/commit/ec9d261e6e7c36a810b50feee263de0e6dcaa42c))

## [1.15.3](https://github.com/Tuntii/viltrum/compare/v1.15.2...v1.15.3) (2026-11-03)

### Performance Improvements

* **tls:** seal AES-GCM in one pass, GHASH with Karatsuba ([b0a8646](https://github.com/Tuntii/viltrum/commit/b0a8646dee78fd3b1514bf674280d53a23c381d0))

## [1.15.2](https://github.com/Tuntii/viltrum/compare/v1.15.1...v1.15.2) (2026-11-03)

### Performance Improvements

* **h2,tls:** batch TLS records per send, stop regrowing h2 write buffers ([e2a727b](https://github.com/Tuntii/viltrum/commit/e2a727b7f99b4cff2b112f12b867015680b9d495))
* **jsonenc:** write fields without attributes directly ([58b7eab](https://github.com/Tuntii/viltrum/commit/58b7eab08edf002626b3bf42806f5ef3803f315f)), closes [#110](https://github.com/Tuntii/viltrum/issues/110) [#110](https://github.com/Tuntii/viltrum/issues/110) [#110](https://github.com/Tuntii/viltrum/issues/110)

## [1.15.1](https://github.com/Tuntii/viltrum/compare/v1.15.0...v1.15.1) (2026-10-31)

### Performance Improvements

* **static:** keep small files in memory, revalidated by stat ([cce1040](https://github.com/Tuntii/viltrum/commit/cce1040cfddbc4abc54b8fd733420a483716d8c8))

## [1.15.0](https://github.com/Tuntii/viltrum/compare/v1.14.0...v1.15.0) (2026-10-31)

### Features

* **fast:** bench server and load client ([a261821](https://github.com/Tuntii/viltrum/commit/a261821473825e250e05822a91c2c49b546e8e24))
* **fast:** measure one commit ([099887e](https://github.com/Tuntii/viltrum/commit/099887e6cfe96a67ce842ed4af12166c0399bdf8))
* **fast:** result selection and publishing ([d1d55b8](https://github.com/Tuntii/viltrum/commit/d1d55b8060a687d164d39dfbcc1aa9710f4035d2))
* **fast:** the page ([57e97e3](https://github.com/Tuntii/viltrum/commit/57e97e38f13c71da7a78b7fd831bd02ec6c24b5a))
* **fast:** timer entry point ([eea3237](https://github.com/Tuntii/viltrum/commit/eea3237ac7c07e26b37f22f15bc23ffc1c71879c))

### Bug Fixes

* **fast:** retry transient failures, bound every step, run as its own user ([5a361ab](https://github.com/Tuntii/viltrum/commit/5a361ab8cb9d1a473be74109fe7e42e71ce14d57))
* **fast:** show the first backfill while it runs ([9ecba67](https://github.com/Tuntii/viltrum/commit/9ecba67b7ef59630822fc1e8ae36dbfd824e8695))
* **middleware:** cors answers only real preflight requests ([d0ad3ea](https://github.com/Tuntii/viltrum/commit/d0ad3ea3ed2fcb0fd16093bae79b1338ce690246))

## [1.14.0](https://github.com/Tuntii/viltrum/compare/v1.13.5...v1.14.0) (2026-10-30)

### Features

* **jsonenc:** encode every type x.json2 does ([bab6544](https://github.com/Tuntii/viltrum/commit/bab6544ab5783a9fda50737a072937463e7073be))

### Bug Fixes

* **jsonenc:** write integer map keys without allocating ([b564645](https://github.com/Tuntii/viltrum/commit/b564645bba87788ffb8b1ce8e9ed814e0b13bc4c))

## [1.13.5](https://github.com/Tuntii/viltrum/compare/v1.13.4...v1.13.5) (2026-10-30)

### Bug Fixes

* **jsonenc:** encode time.Time as RFC 3339, which also builds on V master ([77655e4](https://github.com/Tuntii/viltrum/commit/77655e4aae5eb01c2a569eb4fb7e0e3756781799)), closes [#107](https://github.com/Tuntii/viltrum/issues/107)

## [1.13.4](https://github.com/Tuntii/viltrum/compare/v1.13.3...v1.13.4) (2026-10-29)

### Performance Improvements

* make lending buffers per event cheap again ([7462e09](https://github.com/Tuntii/viltrum/commit/7462e090636a226d9aab8b78e65a67336300fbeb)), closes [#101](https://github.com/Tuntii/viltrum/issues/101)

## [1.13.3](https://github.com/Tuntii/viltrum/compare/v1.13.2...v1.13.3) (2026-10-28)

### Bug Fixes

* harden timeouts, limits and buffers found by a security review ([61d45fb](https://github.com/Tuntii/viltrum/commit/61d45fb4cb4a8ff6a803544cc249df2fa1d44328))

## [1.13.2](https://github.com/Tuntii/viltrum/compare/v1.13.1...v1.13.2) (2026-10-28)

### Bug Fixes

* build, run and stay allocation-free on V master ([b5d6bf6](https://github.com/Tuntii/viltrum/commit/b5d6bf666224c014d78a0b9c6f9a943b95198a10)), closes [vlang/v#31113](https://github.com/vlang/v/issues/31113) [#103](https://github.com/Tuntii/viltrum/issues/103) [#103](https://github.com/Tuntii/viltrum/issues/103)

## [1.13.1](https://github.com/Tuntii/viltrum/compare/v1.13.0...v1.13.1) (2026-10-26)

### Performance Improvements

* lend connection buffers per event from worker pools ([bae2a39](https://github.com/Tuntii/viltrum/commit/bae2a394189b716092fc204c6d4d396b23bed29d))

## [1.13.0](https://github.com/Tuntii/viltrum/compare/v1.12.0...v1.13.0) (2026-10-25)

### Features

* streaming responses and Server-Sent Events over HTTP/2 ([d9d1ef6](https://github.com/Tuntii/viltrum/commit/d9d1ef6ad000433c6efb6f8facffe608f01e47d0))

## [1.12.0](https://github.com/Tuntii/viltrum/compare/v1.11.0...v1.12.0) (2026-10-25)

### Features

* streaming responses and Server-Sent Events on HTTP/1.1 ([604bf59](https://github.com/Tuntii/viltrum/commit/604bf59df8e580c64e923e053cd02d9ced0abbc5))

## [1.11.0](https://github.com/Tuntii/viltrum/compare/v1.10.0...v1.11.0) (2026-10-24)

### Features

* **engine:** deferred responses (c.after) over HTTP/2 ([b40f1f9](https://github.com/Tuntii/viltrum/commit/b40f1f976d1517397989dee0b148a370b1827155))

## [1.10.0](https://github.com/Tuntii/viltrum/compare/v1.9.0...v1.10.0) (2026-10-24)

### Features

* **http1:** static files serve their precompressed .br and .gz copies ([ff57de2](https://github.com/Tuntii/viltrum/commit/ff57de20edbc3667002179cf8866a0449acb7fe8))

### Bug Fixes

* **http1:** no GC scope pins in static file answers ([fcc297a](https://github.com/Tuntii/viltrum/commit/fcc297a9e76b3f6c37f1be28841a55a13752eb23))

## [1.9.0](https://github.com/Tuntii/viltrum/compare/v1.8.0...v1.9.0) (2026-10-24)

### Features

* **engine:** HTTP/2 over TLS, chosen by ALPN on both handshake paths ([1772850](https://github.com/Tuntii/viltrum/commit/1772850ac84486180aeed558d064af32ac7db30e))

## [1.8.0](https://github.com/Tuntii/viltrum/compare/v1.7.0...v1.8.0) (2026-10-24)

### Features

* **engine:** HTTP/2 cleartext (h2c) beside HTTP/1.1 on the same listener ([727fe60](https://github.com/Tuntii/viltrum/commit/727fe60502c50459c08b964294f97756d84efe52))
* **http2:** HPACK header compression, the first piece of HTTP/2 ([5cfed6b](https://github.com/Tuntii/viltrum/commit/5cfed6b0138455be1a3cf2f9b573f073861d17bb))

### Bug Fixes

* **engine:** the buffer shrink limits live in shared code, for the HTTP/2 path off Linux ([0621105](https://github.com/Tuntii/viltrum/commit/062110594eb17d89ae5c5b766270bed8e1799c0d))

## [1.7.0](https://github.com/Tuntii/viltrum/compare/v1.6.1...v1.7.0) (2026-10-24)

### Features

* **engine:** viltrum's own TLS 1.3 handshake for X25519 and RSA certificates ([26e0977](https://github.com/Tuntii/viltrum/commit/26e09772f1b55cb869715ed4ce54039a13da3a41))
* **engine:** X25519 and RSA-PSS signing in C, for the TLS 1.3 handshake ([f644282](https://github.com/Tuntii/viltrum/commit/f644282b1d6e8eaf968fc6f4c0735ade424c00c3))

### Performance Improvements

* **engine:** one TLS handshake per turn of the loop, requests served between ([4df30e0](https://github.com/Tuntii/viltrum/commit/4df30e0355123b3a066281b000bf0ba7907680bf))

## [1.6.1](https://github.com/Tuntii/viltrum/compare/v1.6.0...v1.6.1) (2026-10-24)

### Bug Fixes

* **engine:** empty lines before a request, port 0, and listener setup failures ([c0b30cb](https://github.com/Tuntii/viltrum/commit/c0b30cb157967c9736d56622868338c05f8b6d72))
* **middleware:** logger status for unanswered requests, tab after a gzip q-value ([0096314](https://github.com/Tuntii/viltrum/commit/0096314594cbb44b6be73b3906db981086e3b9e3))
* **router:** refuse a second route with the same method and shape ([d8ac38e](https://github.com/Tuntii/viltrum/commit/d8ac38e703c01d7007b1e3ab91277f39ac9f1c4f))

## [1.6.0](https://github.com/Tuntii/viltrum/compare/v1.5.1...v1.6.0) (2026-10-24)

### Features

* request helpers without a cost on the hot path ([49e67d5](https://github.com/Tuntii/viltrum/commit/49e67d56dcc88407f185bd63bcc70d6cf8e48c82))

## [1.5.1](https://github.com/Tuntii/viltrum/compare/v1.5.0...v1.5.1) (2026-10-24)

### Performance Improvements

* **engine:** wake deferred responses on time, not on the next millisecond ([e9e2749](https://github.com/Tuntii/viltrum/commit/e9e2749b18a590506cd3f6dbe54e5ebd90d66bb8))

## [1.5.0](https://github.com/Tuntii/viltrum/compare/v1.4.0...v1.5.0) (2026-10-23)

### Features

* forms and uploads on the 1.x core (form_value, form_file, form_parts) ([72fe4e3](https://github.com/Tuntii/viltrum/commit/72fe4e36005534d3740ebccde44b1289fc31db64))

### Bug Fixes

* **engine:** handle_raw never answers a deferred response early ([221a6f9](https://github.com/Tuntii/viltrum/commit/221a6f9d27bfc25f43395d759ce7aa83923a609a))
* **engine:** lingering close, 413 at the read cap, EINTR on recv/send ([7fae422](https://github.com/Tuntii/viltrum/commit/7fae4229192be53c228d9bc57d179954e6fb9301))

## [1.4.0](https://github.com/Tuntii/viltrum/compare/v1.3.2...v1.4.0) (2026-10-23)

### Features

* static files on the 1.x core (static_files, c.file) ([d17aa55](https://github.com/Tuntii/viltrum/commit/d17aa55cee94a495d654c1638d812ef267a449b4))

### Bug Fixes

* **static:** report directories without opening them (Windows cannot) ([ccfbbfd](https://github.com/Tuntii/viltrum/commit/ccfbbfdd5b68912e698621fd701b627f2be34466))

## [1.3.2](https://github.com/Tuntii/viltrum/compare/v1.3.1...v1.3.2) (2026-10-22)

### Performance Improvements

* **engine:** TLS 1.3 AES-GCM records on AES-NI and PCLMUL ([d46b538](https://github.com/Tuntii/viltrum/commit/d46b538ff7821aac142e31f49d034bfd6b8e3679))

## [1.3.1](https://github.com/Tuntii/viltrum/compare/v1.3.0...v1.3.1) (2026-10-22)

### Performance Improvements

* **http1:** faster json-comp path: Huffman, CRC, match search, JSON ([ae25eb2](https://github.com/Tuntii/viltrum/commit/ae25eb2d5aa80cc875ecdcf38b8c33253e5080a7))
* **http1:** one pass for framing fields, one copy pass for responses ([050d202](https://github.com/Tuntii/viltrum/commit/050d20209c2e4fb689f6dde6ffe726e1411c7c90))

## [1.3.0](https://github.com/Tuntii/viltrum/compare/v1.2.2...v1.3.0) (2026-10-22)

### Features

* **engine:** WebSocket on the 1.x core ([5364c0b](https://github.com/Tuntii/viltrum/commit/5364c0bd41ff002241af0240e3a3a98ced5a3260))
* **engine:** WebSocket topics and sends from any thread ([9983543](https://github.com/Tuntii/viltrum/commit/998354333e42028dd616d8468d7a31ee4065210c))

## [1.2.2](https://github.com/Tuntii/viltrum/compare/v1.2.1...v1.2.2) (2026-10-21)

### Performance Improvements

* **http1:** gzip on viltrum's own DEFLATE encoder instead of miniz ([e970b7c](https://github.com/Tuntii/viltrum/commit/e970b7ca3b68a3be0197181614961fb976f86ce2))

## [1.2.1](https://github.com/Tuntii/viltrum/compare/v1.2.0...v1.2.1) (2026-10-21)

### Performance Improvements

* **jsonenc:** append in place behind one capacity check ([cdb0328](https://github.com/Tuntii/viltrum/commit/cdb0328655685e37a8cfd95e7be16629aeee414f))

## [1.2.0](https://github.com/Tuntii/viltrum/compare/v1.1.0...v1.2.0) (2026-10-21)

### Features

* **engine:** TLS listeners on the epoll workers ([144eb5a](https://github.com/Tuntii/viltrum/commit/144eb5ac79b219a8ad7885a1784bf22e4d494017))

### Performance Improvements

* **engine:** read ahead under TLS sessions ([c768622](https://github.com/Tuntii/viltrum/commit/c76862219a7e40b85f5029a8e37875982b90ea14))

## [1.1.0](https://github.com/Tuntii/viltrum/compare/v1.0.3...v1.1.0) (2026-10-19)

### Features

* **engine:** deferred responses with Ctx.after, answered from per-worker timers ([b6f1967](https://github.com/Tuntii/viltrum/commit/b6f1967d290c62d1f4135358fc976979071c6481))

### Bug Fixes

* **engine:** take a connection's timer generation from its worker ([8a42b86](https://github.com/Tuntii/viltrum/commit/8a42b867e5249ec0c428aa91e8721915cab13b26))

## [1.0.3](https://github.com/Tuntii/viltrum/compare/v1.0.2...v1.0.3) (2026-10-19)

### Bug Fixes

* **engine:** pool closed connections per worker instead of keeping one per fd ([8a6d52c](https://github.com/Tuntii/viltrum/commit/8a6d52c18141bce0d4e67e97841c7b82f108521d))

## [1.0.2](https://github.com/Tuntii/viltrum/compare/v1.0.1...v1.0.2) (2026-10-17)

### Bug Fixes

* **test:** fix parser fuzz double-eval crash and add non-Linux engine stubs ([4bb5d65](https://github.com/Tuntii/viltrum/commit/4bb5d659767de86095425d0a976d38ed764cf59d))

## [1.0.1](https://github.com/Tuntii/viltrum/compare/v1.0.0...v1.0.1) (2026-10-15)

### Performance Improvements

* **jsonenc,engine:** keep V's per-call GC scope pins off the hot path ([696ffbd](https://github.com/Tuntii/viltrum/commit/696ffbdb8c5964f24259c7987ea761f4d317f6a7))

## [1.0.0](https://github.com/Tuntii/viltrum/compare/v0.13.1...v1.0.0) (2026-10-15)

### ⚠ BREAKING CHANGES

* fn (req Request) Response handlers, HeaderMap and the
TLS, WebSocket, static, form and client features of 0.13 are gone in
1.0; see the README for what returns later.
* strip the tree to the v1 core scope

### Features

* **engine:** per-core epoll workers with SO_REUSEPORT, backpressure and timeouts ([6e24eef](https://github.com/Tuntii/viltrum/commit/6e24eef3cb4232f573e3518b2394e92b56aad824))
* **engine:** socket-free request processing with a zero-allocation gate ([cffaf7f](https://github.com/Tuntii/viltrum/commit/cffaf7ff40df70a2e86d561f847a4345cd63d7f3))
* **http1:** allocation-free byte helpers and GC probe ([1cf8cb0](https://github.com/Tuntii/viltrum/commit/1cf8cb068c51e154223bfa78704e11175233d959))
* **http1:** Ctx with request views, buffered response writer and chain ([9b829b4](https://github.com/Tuntii/viltrum/commit/9b829b4539cd08798cd306b395d94a3d85da60cf))
* **http1:** gzip middleware on miniz with per-worker compressor state ([d503fba](https://github.com/Tuntii/viltrum/commit/d503fbab1b49e6755bf43d287c7be4c7cfc1d6f1))
* **http1:** response writer primitives and a per-second Date cache ([f856b83](https://github.com/Tuntii/viltrum/commit/f856b832b2617be83220507ab26836c7f0750c3a))
* **http1:** resumable Content-Length and chunked framing ([c1ed846](https://github.com/Tuntii/viltrum/commit/c1ed846c84a4add334312b4972236d220187fae7))
* **http1:** span-based request head parser with the v0.13 strictness ([a63e4be](https://github.com/Tuntii/viltrum/commit/a63e4be0dd7ab538dc1dab15b7e29011bfc60106))
* **jsonenc:** compile-time JSON encoder that writes into a buffer ([c3a9878](https://github.com/Tuntii/viltrum/commit/c3a98787c1de26ded7066c116a02351326bd4eca))
* **router:** compiled router with allocation-free matching ([909fec8](https://github.com/Tuntii/viltrum/commit/909fec85baa27e512b85208a976cd17714317f95))
* viltrum 1.0 App API on the zero-allocation core ([386d1cb](https://github.com/Tuntii/viltrum/commit/386d1cbd23f6ecb4115dbd9c4202361bbf2d775b))

### Bug Fixes

* **engine:** fail serve on epoll setup errors, no 100 Continue for HTTP/1.0 ([35a47b5](https://github.com/Tuntii/viltrum/commit/35a47b5f0be6b263882f72a778db828582a46ed2))
* **engine:** per-request read deadlines, failing timeout tests, no accept spin on EMFILE ([fdf7475](https://github.com/Tuntii/viltrum/commit/fdf7475b20bbde0e08b0bf4fc5bc964627b4cf86))
* **http1:** drop header names/values that would split the response ([153e666](https://github.com/Tuntii/viltrum/commit/153e666105002c0e23613cdabf3e5d92f69440ba))
* **http1:** enforce the chunk line limit on complete lines ([4a070ee](https://github.com/Tuntii/viltrum/commit/4a070eec4a836fc574ada2e8d0d578ccf8aa78e0))
* **jsonenc:** shortest round-trip float output ([c19aaea](https://github.com/Tuntii/viltrum/commit/c19aaead5f9717405777520f942b47d630a262ee))
* **router:** static routes win over dynamic ones for every path spelling ([b4ee622](https://github.com/Tuntii/viltrum/commit/b4ee622cdad52793af0b54c56a8f60f2a4499049))

### Code Refactoring

* strip the tree to the v1 core scope ([a8e9188](https://github.com/Tuntii/viltrum/commit/a8e91883069702b35b6c17dd9d6911cfad8eba03))

## [0.13.1](https://github.com/Tuntii/viltrum/compare/v0.13.0...v0.13.1) (2026-10-14)

### Performance Improvements

* gzip middleware on miniz instead of compress.gzip ([b7c083b](https://github.com/Tuntii/viltrum/commit/b7c083b4d36065d27c26f77a4f0a06cd6799e1de))

## [0.13.0](https://github.com/Tuntii/viltrum/compare/v0.12.3...v0.13.0) (2026-10-13)

### Features

* gzip response middleware ([0077f8a](https://github.com/Tuntii/viltrum/commit/0077f8abed2e534575b66dfcba92a164761efb4d))
* **http:** accept chunked request bodies ([251ad3c](https://github.com/Tuntii/viltrum/commit/251ad3c52ecb00a4cfc096cf6e74d96b105e53c8))

## [0.12.3](https://github.com/Tuntii/viltrum/compare/v0.12.2...v0.12.3) (2026-10-13)

### Bug Fixes

* **engine:** build on newer V compilers ([e517557](https://github.com/Tuntii/viltrum/commit/e51755789bac344b2e14ef295c51eb280d473077))
* **engine:** raise listen backlog to 4096 ([a0f4fae](https://github.com/Tuntii/viltrum/commit/a0f4faea0e5db0344573633917d76022f5ec466c))

### Performance Improvements

* **engine:** batch pipelined responses into one write ([5fe5846](https://github.com/Tuntii/viltrum/commit/5fe58469d37f50b3533d20b974d536ddce7a9ccd))
* **engine:** no allocation for non-matching upgrade routes ([33d7214](https://github.com/Tuntii/viltrum/commit/33d721417d5a8d6e9342c772f03217fa8d0aabae))
* **engine:** skip the EAGAIN recv after a short epoll read ([47f58f0](https://github.com/Tuntii/viltrum/commit/47f58f006cd487779005bbb1acdbf3fc0478f26c))
* **http:** build Date header directly, push_many in serializer ([6442ff8](https://github.com/Tuntii/viltrum/commit/6442ff8b46495e8991fd59cb431238763a53b833))
* **http:** keep headers as a field list instead of a map ([9bc9e1d](https://github.com/Tuntii/viltrum/commit/9bc9e1d74b64aa903b911a08ea583c2ddf34e70e))
* **router:** match static routes without splitting the path ([1bd3a92](https://github.com/Tuntii/viltrum/commit/1bd3a928db6bf52fc0c9e113cdc13b2b673b58ec))

## [0.12.2](https://github.com/Tuntii/viltrum/compare/v0.12.1...v0.12.2) (2026-10-12)

### Bug Fixes

* **http:** reject ambiguous framing; fix multipart panic on non-ASCII content-type ([ad9e396](https://github.com/Tuntii/viltrum/commit/ad9e396d8c14295c9e453b91e6d01ad1c312d7a1))

## [0.12.1](https://github.com/Tuntii/viltrum/compare/v0.12.0...v0.12.1) (2026-09-25)

### Bug Fixes

* **engine:** count requests with stdatomic.add_u64 for the V 0.5.2 release compiler ([9e52fdd](https://github.com/Tuntii/viltrum/commit/9e52fddb30a3e7fc7112d80fbb5d9f6319eb909f))

## [0.12.0](https://github.com/Tuntii/viltrum/compare/v0.11.0...v0.12.0) (2026-09-25)

### Features

* **engine:** default I/O stays spawn; E/F medians spawn+recover 243532/207436, bare 226385/208933, epoll_cores=16+recover 244358/261497, bare 245334/264815 (E +0.3%, under +15%) ([77abd55](https://github.com/Tuntii/viltrum/commit/77abd552a9e55f4008daf9cf94045701f6b97d17))

## [0.11.0](https://github.com/Tuntii/viltrum/compare/v0.10.0...v0.11.0) (2026-09-05)

### Features

* **engine:** ConnStats.requests; skip drain/stats on epoll ([1ee3985](https://github.com/Tuntii/viltrum/commit/1ee398511521ffb00f0edb2c95750a36fd726296)), closes [#50](https://github.com/Tuntii/viltrum/issues/50) [#46](https://github.com/Tuntii/viltrum/issues/46)
* **http:** fetch_tls, Host polish, json_i64, multipart binary tests ([349faca](https://github.com/Tuntii/viltrum/commit/349facad679af295f95243aef599c024c87ab936)), closes [#42](https://github.com/Tuntii/viltrum/issues/42) [#43](https://github.com/Tuntii/viltrum/issues/43) [#44](https://github.com/Tuntii/viltrum/issues/44) [#49](https://github.com/Tuntii/viltrum/issues/49)

## [0.10.0](https://github.com/Tuntii/viltrum/compare/v0.9.0...v0.10.0) (2026-09-05)

### Features

* **http:** multipart part limits and safe_filename ([#38](https://github.com/Tuntii/viltrum/issues/38)) ([24e86c2](https://github.com/Tuntii/viltrum/commit/24e86c2cef3df5e4aafde08e9a70fb652ff17305))

### Bug Fixes

* **tls:** drop misleading swap retry; reject NUL in safe_filename ([700b310](https://github.com/Tuntii/viltrum/commit/700b3107d279d5f42b269a88d4d03e363023e4e0))
* **tls:** failed SIGHUP reload keeps the old cert ([#39](https://github.com/Tuntii/viltrum/issues/39)) ([4ddf683](https://github.com/Tuntii/viltrum/commit/4ddf683ebe9da54a1748e6cf4463fb4db47d6a9c)), closes [#40](https://github.com/Tuntii/viltrum/issues/40) [#41](https://github.com/Tuntii/viltrum/issues/41)
* **tls:** retry rebind after drop so a failed swap cannot exit ([bec528a](https://github.com/Tuntii/viltrum/commit/bec528ac3cabe4fd50b830212001ef2db7e6ed9a))

## [0.9.0](https://github.com/Tuntii/viltrum/compare/v0.8.1...v0.9.0) (2026-08-12)

### Features

* form/multipart, extra JSON helpers, cleartext client, TLS SIGHUP reload ([edcdb4a](https://github.com/Tuntii/viltrum/commit/edcdb4a8e458087fc1d8bd4e52c544f24698f8af))

## [0.8.1](https://github.com/Tuntii/viltrum/compare/v0.8.0...v0.8.1) (2026-08-11)

## [0.8.0](https://github.com/Tuntii/viltrum/compare/v0.7.9...v0.8.0) (2026-08-11)

### Features

* **engine:** graceful drain timeout and ConnStats ops hooks ([c8e77d1](https://github.com/Tuntii/viltrum/commit/c8e77d1860b44288f2e5aa358ce6b494e6b00190))

## [0.7.9](https://github.com/Tuntii/viltrum/compare/v0.7.8...v0.7.9) (2026-08-05)

### Performance Improvements

* **http:** experimental Linux epoll reactor (opt-in, default off) ([79adb02](https://github.com/Tuntii/viltrum/commit/79adb02f41e8c375f4934a279e514d146ad9916e))

## [0.7.8](https://github.com/Tuntii/viltrum/compare/v0.7.7...v0.7.8) (2026-08-05)

### Performance Improvements

* **http:** HeaderMap lowered hot path without extra to_lower ([ada4acb](https://github.com/Tuntii/viltrum/commit/ada4acb5d2ac3bed9a4a293df394ac051a631d20))

## [0.7.7](https://github.com/Tuntii/viltrum/compare/v0.7.6...v0.7.7) (2026-08-05)

### Performance Improvements

* **http:** experimental conn_workers pool (blocking) + A/B note ([50b5d4a](https://github.com/Tuntii/viltrum/commit/50b5d4a5139e278345ca263fdfbf7c9b3565042c))

## [0.7.6](https://github.com/Tuntii/viltrum/compare/v0.7.5...v0.7.6) (2026-08-04)

### Performance Improvements

* **http:** PR6 SO_REUSEPORT multi-listener experiment ([#22](https://github.com/Tuntii/viltrum/issues/22)) ([63e516d](https://github.com/Tuntii/viltrum/commit/63e516d8583d388e2204ac6056d8b1d1679c8d01)), closes [#16](https://github.com/Tuntii/viltrum/issues/16)

## [0.7.5](https://github.com/Tuntii/viltrum/compare/v0.7.4...v0.7.5) (2026-08-04)

### Performance Improvements

* **http:** PR5 conn-local assembly and write buffer reuse ([#21](https://github.com/Tuntii/viltrum/issues/21)) ([bf4b78c](https://github.com/Tuntii/viltrum/commit/bf4b78c1b4204a5de523adb0d44cee3705867253)), closes [#16](https://github.com/Tuntii/viltrum/issues/16)

## [0.7.4](https://github.com/Tuntii/viltrum/compare/v0.7.3...v0.7.4) (2026-08-04)

### Performance Improvements

* **http:** PR4 response []u8 builder and header casing cache ([#20](https://github.com/Tuntii/viltrum/issues/20)) ([32a3284](https://github.com/Tuntii/viltrum/commit/32a32845dce657fe64a42190f5de750df070a0ae)), closes [#16](https://github.com/Tuntii/viltrum/issues/16)

## [0.7.3](https://github.com/Tuntii/viltrum/compare/v0.7.2...v0.7.3) (2026-08-04)

### Performance Improvements

* **http:** PR3 single message ownership, no double body clone ([#19](https://github.com/Tuntii/viltrum/issues/19)) ([39b7d14](https://github.com/Tuntii/viltrum/commit/39b7d14ccdf1764a7b55c30a88d1b2b54e03afdf)), closes [#16](https://github.com/Tuntii/viltrum/issues/16)

## [0.7.2](https://github.com/Tuntii/viltrum/compare/v0.7.1...v0.7.2) (2026-07-29)

### Performance Improvements

* **http:** polish PR2 parse_request helpers and edge tests ([#18](https://github.com/Tuntii/viltrum/issues/18)) ([d66e238](https://github.com/Tuntii/viltrum/commit/d66e238e06731ce149b3fc424d7bad215fdfe648))
* **http:** PR2 parse_request byte walk without full bytestr ([#18](https://github.com/Tuntii/viltrum/issues/18)) ([6eef34c](https://github.com/Tuntii/viltrum/commit/6eef34c6db377663d5d1c8b40098203f51c86973))

## [0.7.1](https://github.com/Tuntii/viltrum/compare/v0.7.0...v0.7.1) (2026-07-28)

### Performance Improvements

* **http:** PR1 Axum compare harness and hot-path epic baseline ([#17](https://github.com/Tuntii/viltrum/issues/17)) ([227ae9a](https://github.com/Tuntii/viltrum/commit/227ae9af805b7bc8eca31a8e12b607d6bf33c7ec)), closes [#16](https://github.com/Tuntii/viltrum/issues/16)
* **http:** PR1 baseline harness without design doc share ([#17](https://github.com/Tuntii/viltrum/issues/17)) ([fec76eb](https://github.com/Tuntii/viltrum/commit/fec76ebf4043adec7406eb457b01d0310ec54d1f))

## [0.7.0](https://github.com/Tuntii/viltrum/compare/v0.6.1...v0.7.0) (2026-07-28)

### Features

* **tls:** in-process HTTPS and WSS via mbedtls ([#1](https://github.com/Tuntii/viltrum/issues/1)) ([00ab6c0](https://github.com/Tuntii/viltrum/commit/00ab6c0899c14671f31045a839d14ec34ac7648a))

## [0.6.1](https://github.com/Tuntii/viltrum/compare/v0.6.0...v0.6.1) (2026-07-23)

### Performance Improvements

* **http:** reuse read scratch and cheaper CL/TE scan ([#9](https://github.com/Tuntii/viltrum/issues/9)) ([34c2a13](https://github.com/Tuntii/viltrum/commit/34c2a134652a68e58a5f33ad53146974dbd3184d))

## [0.6.0](https://github.com/Tuntii/viltrum/compare/v0.5.2...v0.6.0) (2026-07-23)

### Features

* **bench:** first-party V WS load client and CI soak ([fc9f626](https://github.com/Tuntii/viltrum/commit/fc9f6269d3febe6523caa59d3708d27944d74582))

## [0.5.2](https://github.com/Tuntii/viltrum/compare/v0.5.1...v0.5.2) (2026-07-23)

### Bug Fixes

* **ws:** idle timeouts, UTF-8 opt-in, soak harness, Conn ref ([356a5eb](https://github.com/Tuntii/viltrum/commit/356a5ebb561824ea8b154d1cded4a6c094a11139)), closes [#4](https://github.com/Tuntii/viltrum/issues/4) [#8](https://github.com/Tuntii/viltrum/issues/8) [#5](https://github.com/Tuntii/viltrum/issues/5) [#6](https://github.com/Tuntii/viltrum/issues/6)

## [0.5.1](https://github.com/Tuntii/viltrum/compare/v0.5.0...v0.5.1) (2026-07-19)

### Bug Fixes

* keep accept loop alive when handle_signals is on ([2a3b3dc](https://github.com/Tuntii/viltrum/commit/2a3b3dc6af30a9a4a532cea1704e96b4d00f5745)), closes [#11](https://github.com/Tuntii/viltrum/issues/11)

From **v0.6.0** onward, entries are produced by [semantic-release](docs/releasing.md) from conventional commits on `main`. Earlier versions were written by hand.

## Unreleased (0.5.x)

### Hardening

- After `app.upgrade` / `app.ws`, Conn read deadline is `max(read_timeout, idle_timeout)` so quiet long-lived streams survive past the short HTTP request timeout (#4)
- Opt-in UTF-8 validation on text frames: `WsOptions{ validate_utf8: true }` closes with **1007** on invalid sequences; default remains off for compat (#8)
- Soak / close-storm harness: `bash benches/soak_ws.sh` (multi-conn echo + rapid open/close; optional `SOAK_SECONDS`) (#5)
- **Fix:** `WsSocket` holds `Conn` by reference (was a copy). Closing the socket then returning to the engine double-closed the TCP fd and raced new accepts under close-storm load
- Soak health check no longer requires `curl` (python sockets); CI runs a short soak + builds the V load client

### Performance

- WS server write path reuses an internal encode scratch buffer (`encode_server_into`) — public `write_text` / `write_binary` / `write_message` unchanged (#6)
- First-party V WS load client: `benches/ws_load_client.v`; `run_ws.sh` defaults to it (`CLIENT=python` keeps optional smoke) (#7)
- WS headline re-baseline (V client): multi-conn aggregate ~**30–40k msg/s** on developer laptop (method noted in `benches/RESULTS.md`)
- HTTP accept/read/write profile note (`benches/HTTP_PROFILE.md`) plus two micro-opts (#9): reuse `read_message` scratch `tmp` across keep-alive requests; engine Content-Length / Transfer-Encoding pre-scan is a byte-level field walk (no full-header `bytestr`+`split`+`to_lower`). No public API change; `RESULTS.md` unchanged (no oha re-run; expected win below the ~10% material bar without measurement)

## 0.5.0 — 2026-07-19

### WebSocket (`ws://`) — first-party engine

- New module `viltrum.ws`: RFC 6455 server framing on `engine.Conn` (not a third-party wrapper)
- `app.ws(pattern, handler)` / `app.ws_opts(pattern, opts, handler)` — handshake + `WsSocket` loop
- Handshake: `Upgrade: websocket`, version 13, `Sec-WebSocket-Accept` (RFC golden vector tested)
- Frames: text, binary, close, ping, pong; client mask required; server unmasked
- Fragmented data rejected (close 1002); message/frame size limits (default 1 MiB)
- Auto-pong (default on); optional `subprotocol` echo; optional `check_origin`
- Example: `examples/ws_echo` · Docs: `docs/ws.md`
- Tests: `v test ws/`

North star: performance and ergonomics stay non-negotiable; WS sits on the same Conn story as HTTP upgrade. `wss://` is v0.6.

## 0.4.0 — 2026-07-19

### Engine / upgrade

- `engine.Conn`: read/write/close/deadlines + pushback buffer for post-message bytes
- `Conn.peer_ip` for upgrade/logging
- `app.upgrade(method, pattern, handler)` — single hijack path; HTTP loop stops for that conn
- `viltrum.switching_protocols` / `Response.switching_protocols` for bare 101 responses
- `ServerOptions.max_conns` — excess accepts get **503** + close
- `ServerOptions.read_header_timeout`
- `ServerOptions.send_date` / `server_header` (opt-in; do not overwrite handler headers)
- `http.http_date` / `viltrum.http_date` for IMF-fixdate
- TE + Content-Length conflict → 400
- Example: `examples/upgrade_echo`
- Design note: `docs/upgrade.md`
- Integration tests: 101 echo, leftover, Date/Server, max_conns 503, peer_ip
- CI runs `v test engine/` and builds upgrade example

### From 0.3.x polish (shipped in this line)

- Docs: connection, deploy, request-response; README non-goals
- Chunked/TE reject; Expect 100-continue; HEAD body omit + GET fallback
- Absolute-form target, OPTIONS `*`; `patch`/`options`/`head`
- `App.server_options` (renamed from `options` for ServerOptions)

## 0.3.2 — 2026-07-18

- Trailing wildcard routes: `/files/*path`
- JSON field helpers: `req.json_string` / `json_int` / `json_bool` (minimal)
- Route middleware: `viltrum.chain([...], handler)` and `Mount.use`
- `scripts/install.sh` for `~/.vmodules` link
- Heavier bench notes (JSON body + higher concurrency)
- features example: wildcard, chain, mount header, json echo

## 0.3.1 — 2026-07-18

- `app.mount`, cors, static_files, parse fuzz, honest oha bench, GitHub Release

## 0.3.0 — 2026-07-18

- Graceful shutdown, idle timeout, recover, timed logger

## 0.2.x — 2026-07-18

- Framing, keep-alive, polish

## 0.1.0 — 2026-07-18

- Initial PoC
