#!/usr/bin/env python3
"""A UDP proxy that loses and reorders datagrams, to test QUIC loss recovery.

    python3 scripts/udp_lossy_proxy.py LISTEN_PORT TARGET_PORT LOSS [REORDER]

Each datagram, either way, is dropped with probability LOSS (0.05 = 5%) and held
back behind the next one with probability REORDER. Every client address gets its
own upstream socket, so the server sees one 4-tuple per client as without the
proxy. Linux, loopback, standard library only: no tc/netem, which would touch
every other service on lo.
"""
import random
import selectors
import signal
import socket
import sys


def main():
    listen_port, target_port = int(sys.argv[1]), int(sys.argv[2])
    loss = float(sys.argv[3])
    reorder = float(sys.argv[4]) if len(sys.argv) > 4 else 0.0
    target = ('127.0.0.1', target_port)
    front = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    front.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 8 << 20)
    front.bind(('127.0.0.1', listen_port))
    front.setblocking(False)
    sel = selectors.DefaultSelector()
    sel.register(front, selectors.EVENT_READ, None)
    ups = {}  # client address -> upstream socket
    held = {}  # (socket id, destination) -> a datagram waiting to go after the next
    stats = {'in': 0, 'dropped': 0, 'reordered': 0}
    # a shell starts background jobs with SIGINT ignored: stop on SIGTERM too
    signal.signal(signal.SIGTERM, signal.default_int_handler)

    def send(sock, data, dest):
        stats['in'] += 1
        if random.random() < loss:
            stats['dropped'] += 1
            return
        key = (id(sock), dest)
        if key in held:
            first = held.pop(key)
            sock.sendto(data, dest)
            sock.sendto(first, dest)
            return
        if random.random() < reorder:
            stats['reordered'] += 1
            held[key] = data
            return
        sock.sendto(data, dest)

    try:
        while True:
            for key, _ in sel.select(timeout=0.05):
                sock = key.fileobj
                client = key.data
                for _ in range(64):
                    try:
                        data, addr = sock.recvfrom(65536)
                    except BlockingIOError:
                        break
                    if client is None:
                        up = ups.get(addr)
                        if up is None:
                            up = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                            up.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 << 20)
                            up.setblocking(False)
                            ups[addr] = up
                            sel.register(up, selectors.EVENT_READ, addr)
                        send(up, data, target)
                    else:
                        send(front, data, client)
            # a held datagram with nothing behind it goes after a quiet moment
            for (sid, dest), data in list(held.items()):
                sock = front if sid == id(front) else next(u for u in ups.values() if id(u) == sid)
                sock.sendto(data, dest)
                del held[(sid, dest)]
    except KeyboardInterrupt:
        print(f"proxy: {stats['in']} datagrams, {stats['dropped']} dropped, "
              f"{stats['reordered']} reordered", file=sys.stderr)


if __name__ == '__main__':
    main()
