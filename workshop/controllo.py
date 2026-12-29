"""Passes one JSON line from stdin to the guardian and prints what it answers."""
import socket, sys, threading
line = sys.stdin.buffer.readline()
s = socket.socket(socket.AF_UNIX)
s.connect("/run/ds4-proxy/controllo.sock")
s.sendall(line)
if b'"ascolta"' in line:
    # Listening ends when the app closes our input.
    def wait():
        sys.stdin.buffer.read()
        s.shutdown(socket.SHUT_WR)
    threading.Thread(target=wait, daemon=True).start()
while d := s.recv(65536):
    sys.stdout.buffer.write(d); sys.stdout.buffer.flush()
