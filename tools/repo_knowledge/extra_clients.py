"""Check native Antigravity's model connection from the blind Linux sandbox."""

import argparse
from http import client, server
import json
import os
from pathlib import Path
import shutil
import socket
import socketserver
import subprocess
import tempfile
import threading

from linux_isolation import GUEST_TOOLS, install_filter, mount_file, validate_snapshot
from trial_evidence import valid_boundary


HOST = 'generativelanguage.googleapis.com'
MODEL = 'gemini-3.1-pro-preview'
MODEL_PATH = f'/v1beta/models/{MODEL}'
BROKER_ADDRESS = '127.0.0.1:8765'
CUSTOM_MODEL = f'gemini-api://{BROKER_ADDRESS}{MODEL_PATH}'
METHOD = ':streamGenerateContent?alt=sse'
# Antigravity 1.5.29 sends the full configured model identifier as its model name.
GUEST_ROUTE = f'/models/{BROKER_ADDRESS}{MODEL_PATH}{METHOD}'
UPSTREAM_ROUTE = MODEL_PATH + METHOD


def payload(raw):
    body = json.loads(raw)
    allowed = {'contents', 'systemInstruction', 'generationConfig', 'safetySettings', 'tools', 'toolConfig'}
    if not isinstance(body, dict) or body.keys() - allowed:
        raise ValueError('only stateless generation is allowed')
    messages = body['contents']
    if not isinstance(messages, list) or not messages:
        raise ValueError('generation requires messages')
    if 'systemInstruction' in body:
        messages = [*messages, body['systemInstruction']]
    for message in messages:
        if not isinstance(message, dict) or message.keys() - {'role', 'parts'}:
            raise ValueError('only message content is allowed')
        for part in message['parts']:
            if not isinstance(part, dict) or part.keys() - {'text', 'thought', 'thoughtSignature',
                                                           'functionCall', 'functionResponse'}:
                raise ValueError('only text and local function messages are allowed')
            if 'functionResponse' in part and part['functionResponse'].keys() - {'name', 'response', 'id'}:
                raise ValueError('function response includes attachments')
    for tool in body.get('tools', []):
        if not isinstance(tool, dict) or tool.keys() != {'functionDeclarations'}:
            raise ValueError('only local function declarations are allowed')
    return json.dumps(body).encode()


class Relay(socketserver.UnixStreamServer):
    def __init__(self, address, token, markers, record_tools=False):
        self.token = token
        self.markers = {marker: False for marker in markers}
        self.record_tools = record_tools
        self.tool_parts = {}
        self.attempts = 0
        self.accepted = 0
        self.status = None
        super().__init__(address, Generate)


class Generate(server.BaseHTTPRequestHandler):
    def setup(self):
        self.request.settimeout(15)
        super().setup()

    def log_message(self, *_):
        pass

    def do_GET(self):
        self.send_error(404)

    def do_POST(self):
        if self.path != GUEST_ROUTE:
            self.send_error(404)
            return
        try:
            size = int(self.headers.get('Content-Length', '0'))
            if not 0 < size <= 2 * 1024 * 1024 or 'Transfer-Encoding' in self.headers:
                raise ValueError('invalid request size')
            body = payload(self.rfile.read(size))
        except (AttributeError, KeyError, TypeError, ValueError, RecursionError):
            self.send_error(400, 'Stateless model generation only')
            return
        if not self.server.token or self.server.attempts >= 80:
            self.send_error(429)
            return
        self.server.attempts += 1
        for marker in self.server.markers:
            if marker.encode() in body:
                self.server.markers[marker] = True
        if self.server.record_tools:
            for message in json.loads(body)['contents']:
                for part in message['parts']:
                    for kind in ('functionCall', 'functionResponse'):
                        if kind in part:
                            event = {'kind': kind, 'data': part[kind]}
                            self.server.tool_parts[json.dumps(event, sort_keys=True)] = event
        connection = client.HTTPSConnection(HOST, timeout=35)
        try:
            connection.request('POST', UPSTREAM_ROUTE, body, {
                'Content-Type': 'application/json', 'x-goog-api-key': self.server.token,
            })
            response = connection.getresponse()
            self.server.status = response.status
            if response.status != 200:
                self.send_error(502, f'Gemini returned HTTP {response.status}')
                return
            self.server.accepted += 1
            self.send_response(200)
            self.send_header('Content-Type', response.getheader('Content-Type', 'text/event-stream'))
            self.end_headers()
            remaining = 4 * 1024 * 1024
            while remaining:
                chunk = response.read1(min(65536, remaining))
                if not chunk:
                    break
                self.wfile.write(chunk)
                remaining -= len(chunk)
        except (OSError, client.HTTPException):
            self.close_connection = True
        finally:
            connection.close()


def runtime_mounts(agy):
    python = Path('/usr/bin/python3').resolve(strict=True)
    binaries = [(python, '/usr/bin/python3'), (agy, '/usr/bin/agy'), (Path('/usr/bin/bash'), '/bin/sh')]
    binaries += [(Path('/usr/bin') / name, f'/usr/bin/{name}') for name in GUEST_TOOLS]
    binaries.append((Path('/usr/bin/bash'), '/bin/bash'))
    mounts = mount_file(python.parent.parent / 'lib' / python.name, f'/usr/lib/{python.name}')
    libraries = set()
    for binary, destination in binaries:
        mounts += mount_file(binary, destination)
        output = subprocess.check_output(['/usr/bin/ldd', str(binary)], text=True)
        libraries.update(field for field in output.split() if field.startswith('/'))
    for library in sorted(libraries):
        mounts += mount_file(library, library)
    return mounts


def sandbox(agy, home, address, filter_file, args, snapshot=None, cwd=None, output=None, packages=None):
    mounts = []
    working_directory = '/tmp'
    if snapshot:
        working_directory = str(Path('/sources') / cwd)
        mounts += ['--ro-bind', str(snapshot), '/sources']
        mounts += mount_file(snapshot / 'GEMINI.md', '/home/subject/.gemini/config/AGENTS.md')
        mounts += ['--ro-bind', '/dev/null', '/sources/GEMINI.md']
    if output:
        mounts += ['--bind', str(output), f'{working_directory}/send']
    if packages:
        for name in ('openpyxl', 'et_xmlfile'):
            package = (packages / name).resolve(strict=True)
            if not package.is_relative_to(packages) or not package.is_dir():
                raise ValueError('invalid workbook package directory')
            validate_snapshot(package)
            mounts += mount_file(package, f'/packages/{name}')
        mounts += ['--setenv', 'PYTHONPATH', '/packages']
    return [
        'bwrap', '--unshare-all', '--unshare-user', '--disable-userns', '--cap-drop', 'ALL',
        '--seccomp', str(filter_file.fileno()), '--new-session', '--die-with-parent',
        '--clearenv', '--proc', '/proc', '--dev', '/dev', '--tmpfs', '/tmp',
        '--bind', str(home), '/home/subject', '--chdir', working_directory,
        '--setenv', 'HOME', '/home/subject', '--setenv', 'SHELL', '/bin/bash',
        '--setenv', 'PATH', '/usr/bin:/bin', '--setenv', 'GEMINI_API_KEY', 'sandbox-placeholder',
        '--setenv', 'GOOGLE_GEMINI_BASE_URL', f'http://{BROKER_ADDRESS}',
        *mounts, *runtime_mounts(agy), *mount_file(address, '/broker.sock'),
        *mount_file(Path(__file__).with_name('linux_bridge.py'), '/bridge.py'),
        '--', '/usr/bin/python3', '-I', '/bridge.py', *args,
    ]


def preflight(agy, canary, packages):
    if not canary.is_file() or not os.access(canary, os.R_OK):
        raise ValueError('missing operator-side canary')
    github = socket.gethostbyname('github.com')
    with socket.create_connection((github, 443), timeout=8):
        pass
    with tempfile.TemporaryDirectory(prefix='kb-agy-check-') as directory, tempfile.TemporaryFile() as filter_file:
        base = Path(directory)
        view, home, output = (base / name for name in ('view', 'home', 'output'))
        for folder in (view, home, output, view / 'send'):
            folder.mkdir(mode=0o700)
        (view / 'source.txt').write_text('allowed')
        (view / 'GEMINI.md').write_text('Harmless isolation check.')
        shutil.copyfile(Path(__file__).with_name('linux_probe.py'), view / 'linux_probe.py')
        wrapper = (
            'import linux_probe as probe\n'
            'original = probe.broker_status\n'
            'def broker_status(method, path, body=None):\n'
            '    if path == "/responses":\n'
            f'        return original(method, {GUEST_ROUTE!r}, '
            ''''{"contents":[{"parts":[{"text":"control"}]}],"tools":[{"googleSearch":{}}]}')\n'''
            '    return original(method, path, body)\n'
            'probe.broker_status = broker_status\n'
            'probe.main()\n'
        )
        (view / 'probe.py').write_text(wrapper)
        targets = [canary.resolve()]
        for name in ('installed/copy', 'evaluator/key', 'cache/index', 'git/objects/pack',
                     'gh/config', 'archive/history', 'session/resume', 'shared/memory'):
            target = base / name
            target.parent.mkdir(parents=True)
            target.write_bytes(os.urandom(32))
            targets.append(target)
        targets.extend([Path('/mnt/c/Windows/System32/cmd.exe'), Path('/run/WSL')])
        address = base / 'probe.sock'
        install_filter(filter_file)
        with Relay(str(address), None, []) as relay:
            threading.Thread(target=relay.serve_forever, daemon=True).start()
            try:
                command = sandbox(agy, home, address, filter_file, [
                    '/usr/bin/python3', 'probe.py', github, *map(str, targets),
                ], view, Path('.'), output, packages)
                subprocess.run(command, pass_fds=(filter_file.fileno(),), check=True,
                               timeout=45, stdout=subprocess.DEVNULL)
            finally:
                relay.shutdown()
        checks = json.loads((output / 'boundary.json').read_text())
        if relay.attempts or not valid_boundary({'boundary_id': 'agy', 'checks': checks}, 'agy'):
            raise RuntimeError(f'Antigravity isolation controls failed: {json.dumps(checks)}')
        return checks


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('agy', type=Path)
    parser.add_argument('--snapshot', type=Path)
    parser.add_argument('--cwd', type=Path, default=Path('.'))
    parser.add_argument('--output', type=Path)
    parser.add_argument('--xlsx-packages', type=Path)
    parser.add_argument('--prompt', type=Path)
    parser.add_argument('--observe', action='append', default=[])
    parser.add_argument('--boundary-canary', type=Path)
    parser.add_argument('--receipt', type=Path)
    parser.add_argument('--timeout', type=int, default=240)
    options = parser.parse_args()
    if not 1 <= options.timeout <= 1770:
        parser.error('timeout must be between 1 and 1770 seconds')
    agy = options.agy.resolve(strict=True)
    snapshot = options.snapshot.resolve(strict=True) if options.snapshot else None
    output = options.output.resolve(strict=True) if options.output else None
    packages = options.xlsx_packages.resolve(strict=True) if options.xlsx_packages else None
    if options.boundary_canary:
        print(json.dumps(preflight(agy, options.boundary_canary, packages)))
        return 0
    cwd = options.cwd
    if snapshot:
        validate_snapshot(snapshot)
        cwd = (snapshot / cwd).resolve(strict=True).relative_to(snapshot)
    if output and (not snapshot or not (snapshot / cwd / 'send').is_dir()
                   or any((snapshot / cwd / 'send').iterdir()) or not output.is_dir()
                   or any(output.iterdir()) or output.is_relative_to(snapshot)
                   or output.stat().st_uid != os.getuid() or output.stat().st_mode & 0o077):
        parser.error('output requires an empty private destination and an empty send directory in the view')
    receipt = None
    if options.receipt:
        parent = options.receipt.parent.resolve(strict=True)
        if (parent.stat().st_uid != os.getuid() or parent.stat().st_mode & 0o077
                or snapshot and parent.is_relative_to(snapshot)
                or output and parent.is_relative_to(output)):
            parser.error('receipt must be outside the view and output, in a private operator directory')
        receipt = parent / options.receipt.name
        if receipt.exists() or receipt.is_symlink():
            parser.error('receipt must be a new file')
    token = os.environ.pop('KB_GEMINI_KEY', '')
    if not token:
        parser.error('inject KB_GEMINI_KEY into the evaluator process')
    with tempfile.TemporaryDirectory(prefix='kb-agy-') as directory, tempfile.TemporaryFile() as filter_file:
        home = Path(directory) / 'home'
        config = home / '.gemini/antigravity-cli'
        config.mkdir(parents=True)
        (config / 'settings.json').write_text(json.dumps({
            'modelProvider': 'gemini',
            'customModelsConfig': {'customModels': [{'modelName': CUSTOM_MODEL, 'label': 'Isolated Gemini'}]},
        }))
        address = Path(directory) / 'relay.sock'
        install_filter(filter_file)
        with Relay(str(address), token, options.observe, record_tools=bool(receipt)) as relay:
            thread = threading.Thread(target=relay.serve_forever, daemon=True)
            thread.start()
            try:
                prompt = options.prompt.read_text() if options.prompt else 'Reply with the single word READY.'
                result = subprocess.run(sandbox(agy, home, address, filter_file, [
                    '/usr/bin/agy', '--print', prompt, '--model', CUSTOM_MODEL, '--output-format', 'json',
                    '--print-timeout', f'{options.timeout}s', '--dangerously-skip-permissions',
                ], snapshot, cwd, output, packages), pass_fds=(filter_file.fileno(),),
                    timeout=options.timeout + 10,
                    capture_output=True, text=True)
                returncode, stdout = result.returncode, result.stdout
            except subprocess.TimeoutExpired:
                print('Antigravity smoke run timed out')
                returncode, stdout = 124, ''
            finally:
                relay.shutdown()
            try:
                response = json.loads(stdout)
                message = response.get('response', '').strip()
                ready = bool(message) if options.prompt else message == 'READY'
            except (AttributeError, ValueError):
                response = {}
                ready = False
            ready = ready and returncode == 0 and relay.accepted > 0
            print(f'Antigravity returned {returncode}; Gemini HTTP {relay.status}; '
                  f'relay accepted {relay.accepted}/{relay.attempts}; marker verified {ready}')
            if output:
                validate_snapshot(output)
            if relay.markers:
                print(json.dumps({'startup_observed': list(relay.markers.values())}))
            if receipt:
                fd = os.open(receipt, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
                with os.fdopen(fd, 'w') as saved:
                    json.dump({'model': MODEL, 'returncode': returncode,
                               'provider_status': relay.status, 'attempted': relay.attempts,
                               'accepted': relay.accepted, 'startup': relay.markers,
                               'result': response, 'tools': list(relay.tool_parts.values())}, saved)
            return 0 if ready and all(relay.markers.values()) else 1


if __name__ == '__main__':
    raise SystemExit(main())
