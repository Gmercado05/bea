"""Launch the local demo and open its address in the default browser."""

import os
import webbrowser

from werkzeug.serving import make_server

from . import create_app


def main():
    host = "127.0.0.1"
    port = int(os.environ.get("BEA_PORT", "5175"))
    with make_server(host, port, create_app(), threaded=True) as server:
        url = f"http://{host}:{server.server_port}"
        print(f"Bea is running at {url}. Press Ctrl+C to stop.", flush=True)
        if os.environ.get("BEA_OPEN_BROWSER", "1") == "1":
            webbrowser.open(url)
        server.serve_forever()


if __name__ == "__main__":
    main()
