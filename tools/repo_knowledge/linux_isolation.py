"""Run a native Linux Codex client with a model-only egress broker."""

import argparse
import ctypes
import errno
from http import client, server
import json
import os
from pathlib import Path
import shutil
import socket
import socketserver
import stat
import subprocess
import sys
import tempfile
import threading


MODEL = 'gpt-6.2-sol'
HOST = 'chatgpt.com'
RESPONSES = '/backend-api/codex/responses'
MAX_REQUEST = 8 * 1024 * 1024
MAX_RESPONSE = 16 * 1024 * 1024
GUEST_TOOLS = (
    'awk', 'basename', 'bash', 'cat', 'cmp', 'cp', 'cut', 'diff', 'dirname', 'find', 'git',
    'grep', 'head', 'ls', 'mkdir', 'mv', 'nl', 'paste', 'readlink', 'realpath', 'rg', 'rm',
    'sed', 'sort', 'stat', 'tail', 'tee', 'touch', 'tr', 'uniq', 'wc', 'xargs',
)
INPUT_TYPES = {
    'message', 'input_text', 'output_text', 'refusal', 'reasoning', 'summary_text',
    'function_call', 'function_call_output', 'custom_tool_call', 'custom_tool_call_output',
}
REQUEST_KEYS = {
    'model', 'instructions', 'input', 'tools', 'tool_choice', 'parallel_tool_calls',
    'reasoning', 'store', 'stream', 'include', 'prompt_cache_key', 'text', 'service_tier',
    'safety_identifier', 'metadata', 'client_metadata', 'truncation', 'max_output_tokens',
    'temperature', 'top_p',
}


def safe_input(value):
    if isinstance(value, list):
        return all(safe_input(item) for item in value)
    if isinstance(value, dict):
        if value.get('type') == 'additional_tools':
            return (not value.keys() - {'type', 'role', 'id', 'tools'}
                    and local_tools(value.get('tools')))
        if value.get('type', 'message') not in INPUT_TYPES:
            return False
        if value.keys() & {'file_id', 'image_url', 'file_url', 'conversation'}:
            return False
        return all(safe_input(item) for item in value.values())
    return True


def local_tools(tools):
    if not isinstance(tools, list):
        return False
    for tool in tools:
        kind = tool.get('type')
        if kind == 'namespace' and local_tools(tool.get('tools')):
            continue
        if kind not in {'function', 'custom'}:
            return False
    return True


def generation_payload(body):
    data = json.loads(body)
    if not isinstance(data, dict) or data.keys() - REQUEST_KEYS or data.get('model') != MODEL:
        raise ValueError('generation only')
    if not local_tools(data.get('tools', [])):
        raise ValueError('hosted tool')
    choice = data.get('tool_choice', 'auto')
    if isinstance(choice, dict):
        choice = choice.get('type')
    if choice not in ('auto', 'none', 'required', 'function', 'custom'):
        raise ValueError('hosted tool choice')
    if not safe_input(data.get('input')):
        raise ValueError('nonlocal input')
    if set(data.get('include', [])) - {'reasoning.encrypted_content'}:
        raise ValueError('nonlocal inclusion')
    data['store'] = False
    for key in ('metadata', 'client_metadata', 'safety_identifier', 'prompt_cache_key'):
        data.pop(key, None)
    return json.dumps(data).encode()


class Broker(socketserver.ThreadingUnixStreamServer):
    daemon_threads = True

    def __init__(self, address, auth):
        self.auth = auth
        self.lock = threading.Lock()
        self.attempts = 0
        self.startup = ()
        self.accepted = 0
        self.status = None
        super().__init__(address, Generation)


class Generation(server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def setup(self):
        self.request.settimeout(60)
        super().setup()

    def do_GET(self):
        # Codex refreshes its catalog independently of the task. Use its local fallback.
        self.send_error(404)

    def do_POST(self):
        if self.path != '/responses':
            self.send_error(404)
            return
        try:
            size = int(self.headers.get('Content-Length', '0'))
            if not 0 < size <= MAX_REQUEST or self.headers.get('Transfer-Encoding'):
                raise ValueError('invalid request size')
            body = generation_payload(self.rfile.read(size))
        except (ValueError, TypeError, AttributeError, RecursionError):
            self.send_error(400, 'Model generation only')
            return
        with self.server.lock:
            if self.server.attempts == 0 and self.server.startup:
                request = json.loads(body)
                context = json.dumps([request.get('instructions'), request.get('input')], ensure_ascii=False)
                missing = [i for i, phrase in enumerate(self.server.startup) if phrase not in context]
                if missing:
                    print('Missing startup entries:', missing, file=sys.stderr)
                    self.send_error(400, 'Incomplete startup')
                    return
                print('Verified global and application guides and skill directory', file=sys.stderr)
            if self.server.attempts >= 80:
                self.send_error(429)
                return
            self.server.attempts += 1
        upstream = client.HTTPSConnection(HOST, timeout=60)
        try:
            upstream.request('POST', RESPONSES, body, self.server.auth)
            response = upstream.getresponse()
            self.server.status = response.status
            if response.status != 200:
                self.send_error(502, f'Model provider returned HTTP {response.status}')
                return
            self.server.accepted += 1
            self.send_response(200)
            self.send_header('Content-Type', response.getheader('Content-Type', 'application/json'))
            self.end_headers()
            remaining = MAX_RESPONSE
            while remaining:
                chunk = response.read1(min(65536, remaining))
                if not chunk:
                    break
                self.wfile.write(chunk)
                remaining -= len(chunk)
        except (OSError, client.HTTPException):
            self.close_connection = True
        finally:
            upstream.close()


def mount_file(source, destination):
    return ['--ro-bind', str(Path(source).resolve(strict=True)), str(destination)]


def runtime_mounts(codex):
    python = Path('/usr/bin/python3').resolve(strict=True)
    mounts = mount_file(python, '/usr/bin/python3')
    mounts += mount_file(python.parent.parent / 'lib' / python.name, f'/usr/lib/{python.name}')
    binaries = {'/bin/bash': '/usr/bin/bash', '/bin/sh': '/usr/bin/bash'}
    binaries.update({f'/usr/bin/{name}': f'/usr/bin/{name}' for name in GUEST_TOOLS})
    libraries = set()
    for source in {str(python), *binaries.values()}:
        output = subprocess.check_output(['/usr/bin/ldd', source], text=True)
        libraries.update(field for field in output.split() if field.startswith('/'))
    for source in sorted(libraries):
        mounts += mount_file(source, source)
    for destination, source in binaries.items():
        mounts += mount_file(source, destination)
    return (mounts + mount_file(codex, '/usr/bin/codex')
            + mount_file(codex.with_name('codex-code-mode-host'), '/usr/bin/codex-code-mode-host'))


def validate_snapshot(snapshot):
    for path in snapshot.rglob('*'):
        info = path.lstat()
        if path.name == '.git' or not (stat.S_ISREG(info.st_mode) or stat.S_ISDIR(info.st_mode)):
            raise ValueError(f'Unexpected snapshot entry {path.relative_to(snapshot)}')


class SyscallArgument(ctypes.Structure):
    _fields_ = [('index', ctypes.c_uint), ('operator', ctypes.c_int),
                ('value', ctypes.c_uint64), ('other', ctypes.c_uint64)]


def install_filter(filter_file):
    """Restrict sockets independently of the private network namespace."""
    seccomp = ctypes.CDLL('libseccomp.so.2')
    seccomp.seccomp_init.argtypes = [ctypes.c_uint32]
    seccomp.seccomp_init.restype = ctypes.c_void_p
    seccomp.seccomp_syscall_resolve_name.argtypes = [ctypes.c_char_p]
    seccomp.seccomp_rule_add_array.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_int,
                                               ctypes.c_uint, ctypes.POINTER(SyscallArgument)]
    seccomp.seccomp_export_bpf.argtypes = [ctypes.c_void_p, ctypes.c_int]
    seccomp.seccomp_release.argtypes = [ctypes.c_void_p]
    allow = 0x7fff0000
    reject = 0x00050000 | errno.EPERM
    compare_equal, compare_greater = 4, 6
    context = seccomp.seccomp_init(allow)
    if not context:
        raise RuntimeError('Cannot initialize socket filter')

    def deny(name, comparison=None):
        syscall = seccomp.seccomp_syscall_resolve_name(name)
        argument = ctypes.byref(comparison) if comparison is not None else None
        if seccomp.seccomp_rule_add_array(context, reject, syscall, int(comparison is not None), argument):
            raise RuntimeError('Cannot apply socket filter')

    try:
        allowed = {socket.AF_UNIX, socket.AF_INET, socket.AF_INET6}
        for name in (b'socket', b'socketpair'):
            for family in sorted(set(range(max(allowed))) - allowed):
                deny(name, SyscallArgument(0, compare_equal, family, 0))
            deny(name, SyscallArgument(0, compare_greater, max(allowed), 0))
        for name in (b'io_uring_setup', b'io_uring_enter', b'io_uring_register'):
            deny(name)
        if seccomp.seccomp_export_bpf(context, filter_file.fileno()):
            raise RuntimeError('Cannot export socket filter')
        filter_file.seek(0)
    finally:
        seccomp.seccomp_release(context)


def sandbox(codex, snapshot, home, ingress, args, filter_fd, cwd=Path('.'), output=None,
            relative_output=None, xlsx_packages=None):
    mounts = []
    if output:
        mounts += ['--bind', str(output), '/out']
    if relative_output:
        mounts += ['--bind', str(output), str(Path('/sources') / cwd / relative_output)]
    if xlsx_packages:
        for name in ('openpyxl', 'et_xmlfile'):
            package = (xlsx_packages / name).resolve(strict=True)
            if not package.is_relative_to(xlsx_packages) or not package.is_dir():
                raise ValueError(f'Invalid {name} package directory')
            validate_snapshot(package)
            mounts += mount_file(package, f'/packages/{name}')
        mounts += ['--setenv', 'PYTHONPATH', '/packages']
    return [
        'bwrap', '--unshare-all', '--unshare-user', '--disable-userns', '--cap-drop', 'ALL',
        '--seccomp', str(filter_fd),
        '--new-session', '--die-with-parent', '--clearenv', '--proc', '/proc', '--dev', '/dev',
        '--tmpfs', '/tmp', '--ro-bind', str(snapshot), '/sources', '--bind', str(home), '/home/subject',
        '--setenv', 'HOME', '/home/subject', '--setenv', 'CODEX_HOME', '/home/subject/.codex',
        '--setenv', 'PATH', '/usr/bin:/bin', '--setenv', 'SHELL', '/bin/bash',
        '--setenv', 'LANG', 'C', '--chdir', str(Path('/sources') / cwd),
        *mounts,
        *runtime_mounts(codex), *mount_file(ingress, '/broker.sock'),
        *mount_file(Path(__file__).with_name('linux_bridge.py'), '/bridge.py'),
        '--', '/usr/bin/python3', '-I', '/bridge.py', *args,
    ]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--codex', type=Path, required=True, help='native static Linux executable')
    parser.add_argument('--auth', type=Path, default=Path.home() / '.codex/auth.json')
    parser.add_argument('--snapshot', type=Path, required=True)
    parser.add_argument('--cwd', type=Path, default=Path('.'), help='application within the snapshot')
    parser.add_argument('--output', type=Path, help='existing private empty directory mounted at /out')
    parser.add_argument('--relative-output', type=Path, help='existing empty directory in the application')
    parser.add_argument('--xlsx-packages', type=Path, help='directory containing trusted XLSX libraries')
    parser.add_argument('--follow-up', type=Path, help='resume the same sealed client session with this prompt')
    parser.add_argument('--require-startup', action='store_true')
    parser.add_argument('--timeout', default=240, type=int)
    parser.add_argument('prompt', type=Path)
    config = parser.parse_args()
    snapshot = config.snapshot.resolve(strict=True)
    if not snapshot.is_dir() or not 1 <= config.timeout <= 1800 or shutil.which('bwrap') is None:
        parser.error('Linux bubblewrap, an existing snapshot and a bounded timeout are required')
    validate_snapshot(snapshot)
    cwd = (snapshot / config.cwd).resolve(strict=True).relative_to(snapshot)
    if not (snapshot / cwd).is_dir():
        parser.error('application must be a directory')
    output = None
    if config.output:
        output = config.output.resolve(strict=True)
        if not output.is_dir() or any(output.iterdir()) or output.is_relative_to(snapshot):
            parser.error('output must be an empty directory outside the snapshot')
        if output.stat().st_uid != os.getuid() or output.stat().st_mode & 0o077:
            parser.error('output must be private to the current operator')
    relative_output = None
    if config.relative_output:
        if output is None:
            parser.error('relative output requires --output')
        app = snapshot / cwd
        destination = (app / config.relative_output).resolve(strict=True)
        if destination == app or not destination.is_dir() or any(destination.iterdir()):
            parser.error('relative output must be an existing empty application subdirectory')
        relative_output = destination.relative_to(app)
    tokens = json.loads(config.auth.read_text())['tokens']
    auth = {
        'Authorization': 'Bearer ' + tokens['access_token'],
        'ChatGPT-Account-Id': tokens['account_id'],
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
        'originator': 'codex_cli_rs',
    }
    with tempfile.TemporaryDirectory(prefix='kb-blind-') as workspace:
        home = Path(workspace) / 'home'
        home.mkdir()
        codex_home = home / '.codex'
        codex_home.mkdir()
        if config.require_startup:
            global_guide = (snapshot / 'AGENTS.md').read_text(encoding='utf-8')
            app_guide = (snapshot / cwd / 'AGENTS.md').read_text(encoding='utf-8')
            (codex_home / 'AGENTS.md').write_text(global_guide, encoding='utf-8')
        (codex_home / 'config.toml').write_text(
            'model_provider = "blind"\nweb_search = "disabled"\n'
            'model_reasoning_effort = "medium"\n'
            '[model_providers.blind]\nname = "Model broker"\n'
            'base_url = "http://127.0.0.1:8765"\nwire_api = "responses"\n'
        )
        address = Path(workspace) / 'ingress.sock'
        with Broker(str(address), auth) as broker, tempfile.TemporaryFile() as filter_file:
            if config.require_startup:
                broker.startup = (global_guide.strip().splitlines()[1:3][-1],
                                  app_guide.strip().splitlines()[0], 'pop-business-rules/SKILL.md')
            install_filter(filter_file)
            filter_fd = filter_file.fileno()
            thread = threading.Thread(target=broker.serve_forever, daemon=True)
            thread.start()
            try:
                command = sandbox(config.codex, snapshot, home, address, [
                    '/usr/bin/codex', 'exec', '--skip-git-repo-check', '--json', '-m', MODEL,
                    '--dangerously-bypass-approvals-and-sandbox', '-',
                ], filter_fd, cwd=cwd, output=output, relative_output=relative_output,
                    xlsx_packages=config.xlsx_packages.resolve(strict=True) if config.xlsx_packages else None)
                result = subprocess.run(command, input=config.prompt.read_bytes(),
                                        timeout=config.timeout, pass_fds=(filter_fd,))
                if config.follow_up and result.returncode == 0 and broker.accepted:
                    filter_file.seek(0)
                    result = subprocess.run(command[:-1] + ['resume', '--last', '-'],
                                            input=config.follow_up.read_bytes(), timeout=config.timeout,
                                            pass_fds=(filter_fd,))
            finally:
                broker.shutdown()
                print(f'Broker accepted {broker.accepted}/{broker.attempts}; HTTP {broker.status}', file=sys.stderr)
            if output:
                validate_snapshot(output)
            return result.returncode or int(broker.accepted == 0)


if __name__ == '__main__':
    sys.exit(main())
