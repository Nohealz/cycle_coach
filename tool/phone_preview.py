"""Serve the local phone preview, rebuild it, or run with Flutter hot reload."""
import argparse
import functools
import http.client
import http.server
import os
from pathlib import Path
import shutil
import subprocess
import webbrowser

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / 'build' / 'phone-preview'
ADDRESS = ('127.0.0.1', 8743)
URL = f'http://{ADDRESS[0]}:{ADDRESS[1]}/'


class PreviewServer(http.server.ThreadingHTTPServer):
    # On Windows SO_REUSEADDR can create a second listener on a live port.
    allow_reuse_address = os.name != 'nt'
    allow_reuse_port = False


def flutter(*args):
    executable = shutil.which('flutter')
    if not executable:
        raise SystemExit('Add Flutter to PATH to compile the preview.')
    subprocess.run(
        [executable, *args, '--target=lib/main_preview.dart', '--no-web-resources-cdn'],
        cwd=ROOT, check=True,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--live', action='store_true', help='Start Flutter in Chrome')
    mode.add_argument('--build', action='store_true', help='Refresh the static preview and exit')
    parser.add_argument('--no-browser', action='store_true', help='Serve without opening a tab')
    options = parser.parse_args()
    if options.live:
        flutter('run', '-d', 'chrome', '--web-hostname=127.0.0.1', '--web-port=8744')
        return
    if options.build or not (OUTPUT / 'main.dart.js').is_file():
        # Avoid serving the previous rehearsal after a local rebuild.
        flutter('build', 'web', '--release', '--pwa-strategy=none', '--output=build/phone-preview')
        if options.build:
            return

    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(OUTPUT))
    try:
        server = PreviewServer(ADDRESS, handler)
    except OSError as error:
        # A second launch can reuse this project's server.
        connection = http.client.HTTPConnection(*ADDRESS, timeout=2)
        try:
            connection.request('GET', '/version.json')
            response = connection.getresponse()
            if response.status != 200 or response.read(4096) != (OUTPUT / 'version.json').read_bytes():
                raise SystemExit('Port 8743 is in use by another app.')
        except (OSError, http.client.HTTPException):
            raise SystemExit(f'Could not start the preview at {URL} ({error})')
        finally:
            connection.close()
        print('Already running at', URL)
        if not options.no_browser:
            webbrowser.open(URL)
        return

    with server:
        print('Cycle Coach is running at', URL, 'Press Ctrl+C to stop.', flush=True)
        if not options.no_browser:
            webbrowser.open(URL)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == '__main__':
    main()
