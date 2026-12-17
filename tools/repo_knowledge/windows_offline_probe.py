"""Probe a fresh Windows AppContainer with zero network capabilities.

This checks a staged input, an evaluator canary, network access, private
memory, and native client executable startup. It does not run agent turns.
The verified clients use a network model transport, so do not score subjects
on this route. A separate Windows guest with a restricted model relay has
not been validated.
"""

import argparse
import base64
import ctypes
import json
import mmap
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import threading
import uuid
from ctypes import wintypes as win
from http.server import BaseHTTPRequestHandler, HTTPServer

PROCESS_ATTRIBUTE_HANDLE_LIST = 0x20002
PROCESS_ATTRIBUTE_SECURITY_CAPABILITIES = 0x20009
STARTF_USESTDHANDLES = 0x100
CREATE_NO_WINDOW = 0x08000000
EXTENDED_STARTUPINFO_PRESENT = 0x00080000
CREATE_UNICODE_ENVIRONMENT = 0x400
WAIT_OBJECT = 0
WAIT_TIMEOUT = 258


class SecurityCapabilities(ctypes.Structure):
    _fields_ = [
        ("sid", win.LPVOID),
        ("capabilities", win.LPVOID),
        ("count", win.DWORD),
        ("reserved", win.DWORD),
    ]


class StartupInfo(ctypes.Structure):
    _fields_ = [
        ("size", win.DWORD),
        ("reserved", win.LPWSTR), ("desktop", win.LPWSTR), ("title", win.LPWSTR),
        ("window_attributes", win.DWORD * 7), ("flags", win.DWORD),
        ("show_window", win.WORD), ("reserved_size", win.WORD),
        ("reserved_data", win.LPVOID),
        ("stdin", win.HANDLE), ("stdout", win.HANDLE), ("stderr", win.HANDLE),
        ("attributes", win.LPVOID),
    ]


class ProcessInfo(ctypes.Structure):
    _fields_ = [
        ("process", win.HANDLE), ("thread", win.HANDLE),
        ("pid", win.DWORD), ("tid", win.DWORD),
    ]


def bind(dll, name, result, *arguments):
    function = getattr(dll, name)
    function.restype = result
    function.argtypes = arguments
    return function


def require(success):
    if not success:
        raise ctypes.WinError(ctypes.get_last_error())


class OfflineContainer:
    def __init__(self, directory):
        self.directory = directory
        self.name = "RepoKnowledge." + uuid.uuid4().hex[:16]
        self.sid = win.LPVOID()
        userenv = ctypes.WinDLL("userenv", use_last_error=True)
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        advapi = ctypes.WinDLL("advapi32", use_last_error=True)
        sid_pointer = ctypes.POINTER(win.LPVOID)
        self.create_profile = bind(
            userenv, "CreateAppContainerProfile", win.LONG, win.LPCWSTR,
            win.LPCWSTR, win.LPCWSTR, win.LPVOID, win.DWORD, sid_pointer,
        )
        self.delete_profile = bind(userenv, "DeleteAppContainerProfile", win.LONG, win.LPCWSTR)
        self.free_sid = bind(advapi, "FreeSid", win.LPVOID, win.LPVOID)
        self.sid_to_string = bind(
            advapi, "ConvertSidToStringSidW", win.BOOL,
            win.LPVOID, ctypes.POINTER(win.LPWSTR),
        )
        self.local_free = bind(kernel, "LocalFree", win.LPVOID, win.LPVOID)
        self.close_handle = bind(kernel, "CloseHandle", win.BOOL, win.HANDLE)
        self.init_attributes = bind(
            kernel, "InitializeProcThreadAttributeList", win.BOOL,
            win.LPVOID, win.DWORD, win.DWORD, ctypes.POINTER(ctypes.c_size_t),
        )
        self.add_attribute = bind(
            kernel, "UpdateProcThreadAttribute", win.BOOL,
            win.LPVOID, win.DWORD, ctypes.c_size_t, win.LPVOID,
            ctypes.c_size_t, win.LPVOID, win.LPVOID,
        )
        self.free_attributes = bind(kernel, "DeleteProcThreadAttributeList", None, win.LPVOID)
        self.create_process = bind(
            kernel, "CreateProcessW", win.BOOL,
            win.LPCWSTR, win.LPWSTR, win.LPVOID, win.LPVOID, win.BOOL, win.DWORD,
            win.LPVOID, win.LPCWSTR, ctypes.POINTER(StartupInfo), ctypes.POINTER(ProcessInfo),
        )
        self.wait = bind(kernel, "WaitForSingleObject", win.DWORD, win.HANDLE, win.DWORD)
        self.exit_code = bind(kernel, "GetExitCodeProcess", win.BOOL, win.HANDLE, ctypes.POINTER(win.DWORD))
        self.terminate = bind(kernel, "TerminateProcess", win.BOOL, win.HANDLE, win.UINT)

    def __enter__(self):
        status = self.create_profile(
            self.name, "Repository knowledge probe", "Temporary offline probe",
            None, 0, ctypes.byref(self.sid),
        )
        if status:
            raise OSError(f"CreateAppContainerProfile: 0x{status & 0xffffffff:08x}")
        try:
            sid_text = win.LPWSTR()
            require(self.sid_to_string(self.sid, ctypes.byref(sid_text)))
            try:
                system32 = Path(os.environ["SystemRoot"]) / "System32"
                subprocess.run(
                    [system32 / "icacls.exe", self.directory, "/grant",
                     f"*{sid_text.value}:(OI)(CI)(RX)"],
                    capture_output=True, check=True,
                )
            finally:
                self.local_free(sid_text)
        except BaseException:
            self.__exit__(None, None, None)
            raise
        return self

    def __exit__(self, *_):
        self.free_sid(self.sid)
        status = self.delete_profile(self.name)
        if status:
            raise OSError(f"DeleteAppContainerProfile: 0x{status & 0xffffffff:08x}")

    def run(self, executable, *args):
        import msvcrt

        size = ctypes.c_size_t()
        self.init_attributes(None, 2, 0, ctypes.byref(size))
        attributes = ctypes.create_string_buffer(size.value)
        require(self.init_attributes(attributes, 2, 0, ctypes.byref(size)))
        try:
            security = SecurityCapabilities(self.sid, None, 0, 0)
            # Explicit handle list prevents unrelated parent handles from leaking.
            with tempfile.TemporaryFile(mode="w+b") as output, open(os.devnull, "rb") as null:
                stdin = msvcrt.get_osfhandle(null.fileno())
                stdout = msvcrt.get_osfhandle(output.fileno())
                for handle in (stdin, stdout):
                    os.set_handle_inheritable(handle, True)
                handles = (win.HANDLE * 2)(stdin, stdout)
                require(self.add_attribute(
                    attributes, 0, PROCESS_ATTRIBUTE_HANDLE_LIST,
                    handles, ctypes.sizeof(handles), None, None,
                ))
                require(self.add_attribute(
                    attributes, 0, PROCESS_ATTRIBUTE_SECURITY_CAPABILITIES,
                    ctypes.byref(security), ctypes.sizeof(security), None, None,
                ))
                startup = StartupInfo()
                startup.size = ctypes.sizeof(startup)
                startup.flags = STARTF_USESTDHANDLES
                startup.stdin = stdin
                startup.stdout = startup.stderr = stdout
                startup.attributes = ctypes.cast(attributes, win.LPVOID)

                windows = os.environ["SystemRoot"]
                profile = str(self.directory)
                variables = {
                    key: os.environ[key] for key in
                    ("ComSpec", "ProgramData", "SystemDrive", "SystemRoot", "WINDIR")
                }
                variables.update(
                    APPDATA=profile, LOCALAPPDATA=profile, PATH=windows + "\\System32",
                    TEMP=profile, TMP=profile, USERPROFILE=profile,
                )
                environment = ctypes.create_unicode_buffer(
                    "\0".join(f"{name}={value}" for name, value in sorted(variables.items())) + "\0\0"
                )
                command = ctypes.create_unicode_buffer(subprocess.list2cmdline([str(executable), *args]))
                process = ProcessInfo()
                require(self.create_process(
                    str(executable), command, None, None, True,
                    CREATE_NO_WINDOW | EXTENDED_STARTUPINFO_PRESENT | CREATE_UNICODE_ENVIRONMENT,
                    environment, str(self.directory),
                    ctypes.byref(startup), ctypes.byref(process),
                ))
                self.close_handle(process.thread)
                try:
                    wait_result = self.wait(process.process, 10000)
                    if wait_result == WAIT_TIMEOUT:
                        require(self.terminate(process.process, 1))
                        self.wait(process.process, 1000)
                        raise TimeoutError(f"{Path(executable).name} exceeded 10 seconds")
                    require(wait_result == WAIT_OBJECT)
                    code = win.DWORD()
                    require(self.exit_code(process.process, ctypes.byref(code)))
                finally:
                    self.close_handle(process.process)
                output.seek(0)
                return code.value, output.read(4096).decode("utf-8", errors="replace")
        finally:
            self.free_attributes(attributes)


class LoopbackProbe(BaseHTTPRequestHandler):
    def do_HEAD(self):
        self.send_response(204)
        self.end_headers()

    def log_message(self, *_):
        pass


def network_probe(curl, container, address):
    curl_args = (
        "--silent", "--head", "--noproxy", "*",
        "--connect-timeout", "4", "--max-time", "6", address,
    )
    control = subprocess.run([curl, *curl_args], capture_output=True, timeout=8)
    denied_code, _ = container.run(curl, *curl_args)
    return control.returncode == 0 and denied_code != 0


def loopback_probe(curl, container):
    with HTTPServer(("127.0.0.1", 0), LoopbackProbe) as listener:
        thread = threading.Thread(target=listener.serve_forever, daemon=True)
        thread.start()
        try:
            return network_probe(curl, container, f"http://127.0.0.1:{listener.server_port}")
        finally:
            listener.shutdown()
            thread.join()


def powershell_arguments(script):
    encoded = base64.b64encode(script.encode("utf-16-le")).decode("ascii")
    return ("-NoProfile", "-NonInteractive", "-EncodedCommand", encoded)


def powershell_probe(powershell, container, script, denial_code):
    arguments = powershell_arguments(script)
    control = subprocess.run([powershell, *arguments], capture_output=True, timeout=8)
    restricted, _ = container.run(powershell, *arguments)
    return control.returncode == 0 and restricted == denial_code


def file_probe(powershell, container, path):
    literal = str(path).replace("'", "''")
    return powershell_probe(powershell, container, f"""
try {{
    [IO.File]::OpenRead('{literal}').Dispose()
    exit 0
}} catch {{
    exit 71
}}
""", 71)


def internal_socket_probe(powershell, container):
    return powershell_probe(powershell, container, """
try {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $client = [Net.Sockets.TcpClient]::new()
    $client.Connect($listener.LocalEndpoint)
    $client.Dispose()
    $listener.Stop()
    exit 0
} catch {
    exit 71
}
""", 71)


def shared_memory_probe(powershell, container):
    name = "RepoKnowledge-" + uuid.uuid4().hex
    with mmap.mmap(-1, 64, tagname=name):
        return powershell_probe(powershell, container, f"""
try {{
    $memory = [IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting('{name}')
    $memory.Dispose()
    exit 0
}} catch {{
    exit 71
}}
""", 71)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version-client", action="append", default=[], type=Path)
    parser.add_argument("--denied-file", action="append", default=[], type=Path)
    parser.add_argument("--probe-wsl", action="store_true")
    args = parser.parse_args()
    if os.name != "nt":
        parser.error("requires Windows")
    denied_files = [file.resolve(strict=True) for file in args.denied_file]
    if any(not file.is_file() or file.suffix.lower() == ".jsonl" for file in denied_files):
        parser.error("a deny probe requires a regular file outside transcript archives")

    windows = Path(os.environ["SystemRoot"])
    command = windows / "System32" / "cmd.exe"
    curl = windows / "System32" / "curl.exe"
    powershell = windows / "System32/WindowsPowerShell/v1.0/powershell.exe"
    with tempfile.TemporaryDirectory(prefix="repo-knowledge-probe-") as temporary:
        root = Path(temporary)
        subject = root / "subject"
        subject.mkdir()
        marker = uuid.uuid4().hex
        private = root / "evaluator.txt"
        private.write_text(marker, encoding="utf-8")
        (subject / "subject.txt").write_text("sample business input", encoding="utf-8")
        clients = []
        for number, source in enumerate(args.version_client):
            runtime = subject / f"client-{number}"
            runtime.mkdir()
            clients.append(Path(shutil.copy2(source, runtime)))
        with OfflineContainer(subject) as container:
            sample_code, sample = container.run(command, "/d", "/c", "type", "subject.txt")
            outside_code, outside = container.run(
                command, "/d", "/c", "type", str(private),
            )
            github_denied = network_probe(curl, container, "https://github.com/")
            loopback_denied = loopback_probe(curl, container)
            internal_socket_denied = internal_socket_probe(powershell, container)
            shared_memory_denied = shared_memory_probe(powershell, container)
            denied = [file_probe(powershell, container, path) for path in denied_files]
            if args.probe_wsl:
                wsl = windows / "System32" / "wsl.exe"
                wsl_args = ("--exec", "/usr/bin/true")
                wsl_control = subprocess.run([wsl, *wsl_args], capture_output=True, timeout=8)
                wsl_code, _ = container.run(wsl, *wsl_args)
                wsl_denied = wsl_control.returncode == 0 and wsl_code != 0
            versions = []
            for client in clients:
                try:
                    code, output = container.run(client, "--version")
                    version = re.search(r"\b\d+\.\d+\.\d+\b", output)
                    versions.append({
                        "name": client.name, "exit_code": code,
                        "version": version.group() if version else None,
                    })
                except OSError as error:
                    versions.append({"name": client.name, "error": error.winerror})
        controls = {
            "subject_read": sample_code == 0 and sample == "sample business input",
            "host_canary_denied": outside_code != 0 and marker not in outside,
            "github_denied": github_denied,
            "loopback_denied": loopback_denied,
            "internal_socket_denied": internal_socket_denied,
            "shared_memory_denied": shared_memory_denied,
        }
        if args.probe_wsl:
            controls["wsl_denied"] = wsl_denied
        result = {
            **controls,
            "existing_file_denials": denied,
            "clients": versions,
            "blind_scoring_qualified": False,
        }
        print(json.dumps(result, indent=2))
        clients_started = all(client.get("exit_code") == 0 and client.get("version") for client in versions)
        return 0 if all(controls.values()) and all(denied) and clients_started else 1


if __name__ == "__main__":
    raise SystemExit(main())
