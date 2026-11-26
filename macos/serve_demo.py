"""Run the app's bundled Flask interface on an available loopback port."""

import argparse
from pathlib import Path
import sys
from threading import Thread

from werkzeug.serving import make_server

from bea import create_app


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database", required=True, type=Path)
    parser.add_argument("--exit-with-parent", action="store_true")
    args = parser.parse_args()
    app = create_app({"DATABASE": args.database})
    host = "127.0.0.1"
    with make_server(host, 0, app, threaded=True) as server:
        if args.exit_with_parent:
            def monitor_parent():
                sys.stdin.buffer.read()
                server.shutdown()

            Thread(target=monitor_parent, daemon=True).start()
        print(f"http://{host}:{server.server_port}", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
