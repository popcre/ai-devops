"""Forward the sandbox's loopback connection to its sole broker socket."""

import selectors
import socket
import socketserver
import subprocess
import sys
import threading


class Forward(socketserver.BaseRequestHandler):
    def handle(self):
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as broker:
            broker.connect('/broker.sock')
            with selectors.DefaultSelector() as pending:
                pending.register(self.request, selectors.EVENT_READ, broker)
                pending.register(broker, selectors.EVENT_READ, self.request)
                while pending.get_map():
                    events = pending.select(timeout=90)
                    if not events:
                        return
                    for connection, _ in events:
                        chunk = connection.fileobj.recv(65536)
                        if chunk:
                            connection.data.sendall(chunk)
                        else:
                            pending.unregister(connection.fileobj)
                            connection.data.shutdown(socket.SHUT_WR)


if __name__ == '__main__':
    with socketserver.ThreadingTCPServer(('127.0.0.1', 8765), Forward) as bridge:
        bridge.daemon_threads = True
        threading.Thread(target=bridge.serve_forever, daemon=True).start()
        sys.exit(subprocess.call(sys.argv[1:]))
