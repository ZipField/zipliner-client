"""Elevated, authenticated loopback helper. No deletion or replacement commands."""
import ctypes
import hashlib
import json
import os
from pathlib import Path
import select
import socket
import threading
import time
import traceback

import pydivert

from frame_stream import DownstreamFilter
from transport import Redirector, owner_is_game, SERVER_PORT, pump_downstream, release_received_snapshot, close_divert
from weak_state import WeakState
from helper_hotkeys import HelperHotkeys
from coordinate_gate import PositionEvidence, ConnectionGate
from driver_service import unload_driver
from process_identity import process_identity
from network_log import NetworkLog

UPSTREAM_CONNECT_TIMEOUT = 10
RELAY_RETRY_WINDOW_SECONDS = 15
RELAY_WAIT_SECONDS = 5


class Engine:
    def __init__(self, control, diagnostic_log=False, target_executable='Endfield.exe'):
        self.target_executable = target_executable
        self.control = control
        self.state = WeakState()
        self.stop = threading.Event()
        self.divert_stop = threading.Event()
        self.lock = threading.RLock()
        self.write_lock = threading.Lock()
        self.connections = {}
        self.next_id = 0
        self.network = self.listener = self.redirector = None
        self.logger = None
        self.diagnostic_log = diagnostic_log
        self.started = time.monotonic()
        self.enabled_request_id = 0
        self.mutex = None
        self.positions = PositionEvidence()
        self.hotkeys = HelperHotkeys(self.hotkey_event)
        self.closing = False
        self.closed = False
        self.relay_attempts = {}
        self.relay_window_end = None
        self.phase = 'startup'
        self.driver_attempted = False
        self.divert_worker = None
        self.handshake_log_counts = {}
        self.client_data_seen = set()
        self.identity = None

    def arm_relay_timeout(self, route_key):
        with self.lock:
            if (self.closing or self.stop.is_set() or not self.state.active()
                    or any(c['receiving'] for c in self.connections.values())):
                return
            now = time.monotonic()
            if self.relay_window_end is None:
                self.relay_window_end = now + RELAY_RETRY_WINDOW_SECONDS
            if now <= self.relay_window_end:
                # Retransmitted SYNs share one deadline. A new socket gets its own.
                self.relay_attempts.setdefault(route_key, now + RELAY_WAIT_SECONDS)

    def check_relay_timeout(self):
        with self.lock:
            now = time.monotonic()
            expired = {key for key, deadline in self.relay_attempts.items() if now >= deadline}
            if not expired:
                return
            waiting = any(now < deadline for deadline in self.relay_attempts.values())
            if not waiting:
                self.stop.set()
            stalled = [sock for connection in self.connections.values()
                       if not connection['receiving']
                       and (connection['route']['remote'], connection['route']['client_port']) in expired
                       for sock in connection['sockets']]
        if not waiting:
            self.fail_open()
            return
        for sock in stalled:
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass

    def fail_open(self):
        self.state.enable(False)
        self.stop.set()
        self.log('RECONNECT_CONNECT_TIMEOUT', intercepted_connections=len(self.connections))
        self.send(event='error', phase='reconnect_timeout',
                  message='弱网未能建立游戏连接，正在关闭弱网并恢复直连。请在游戏内重试连接。')

    def hotkey_event(self, action, revision):
        if self.closing or self.stop.is_set():
            return
        self.log('HOTKEY', action=action, hotkey_revision=revision)
        self.send(event='hotkey', action=action, hotkey_revision=revision)

    def send(self, **fields):
        data = (json.dumps(fields, ensure_ascii=True) + '\n').encode()
        with self.write_lock:
            self.control.sendall(data)

    def log(self, event, **fields):
        if self.logger:
            self.logger.write(event, **fields)

    def open(self, log_directory):
        root = Path(log_directory) / 'network_logs' / time.strftime('%Y%m%d_%H%M%S')
        root.mkdir(parents=True, exist_ok=True)
        self.logger = NetworkLog(root, self.started, self.diagnostic_log)
        self.log('HELPER_STARTED', pid=os.getpid(), diagnostic_log=self.diagnostic_log)
        self.phase = 'permissions'
        self.identity = process_identity()
        self.log('HELPER_IDENTITY', **self.identity)
        if (not self.identity['elevated'] or self.identity['integrity_rid'] < 0x3000
                or not self.identity['admin_member']):
            raise PermissionError('网络辅助程序未获得提升后的管理员权限，未开启弱网。请重新开启并允许管理员授权。')
        kernel = ctypes.WinDLL('kernel32', use_last_error=True)
        kernel.CreateMutexW.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_wchar_p]
        kernel.CreateMutexW.restype = ctypes.c_void_p
        kernel.CloseHandle.argtypes = [ctypes.c_void_p]
        self.mutex = kernel.CreateMutexW(None, False, 'Local\\EndfieldTrafficHotkeys')
        if not self.mutex:
            raise ctypes.WinError(ctypes.get_last_error())
        if ctypes.get_last_error() == 183:
            kernel.CloseHandle(self.mutex)
            self.mutex = None
            raise RuntimeError('旧弱网工具仍在运行，请先退出旧工具后再开启。')
        self.thread(lambda: self.hotkeys.run(self.stop))

    def open_network(self):
        if self.network is not None:
            self.redirector.resume_new_connections()
            return
        self.phase = 'relay_listener'
        self.listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.listener.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
        self.listener.bind(('0.0.0.0', 0))
        self.listener.listen(16)
        self.listener.settimeout(0.2)
        port = self.listener.getsockname()[1]
        self.log('LISTENER_OPENED', address='0.0.0.0', port=port,
                 backlog=16, server_port=SERVER_PORT)
        self.redirector = Redirector(port, is_game=lambda packet: owner_is_game(packet, self.target_executable), on_event=lambda event, **fields: self.log(event, **fields))
        self.phase = 'driver_files'
        from pydivert import windivert_dll
        dll_path = Path(windivert_dll.DLL_PATH)
        driver_path = dll_path.with_name('WinDivert64.sys')
        def file_info(path):
            try:
                stat = path.stat()
                return {'path': str(path), 'exists': True, 'bytes': stat.st_size}
            except OSError as error:
                return {'path': str(path), 'exists': False,
                        'winerror': getattr(error, 'winerror', None), 'error': str(error)}
        self.log('DRIVER_FILES', dll=file_info(dll_path), driver=file_info(driver_path))
        self.phase = 'driver_open'
        self.driver_attempted = True
        self.log('DRIVER_OPEN_STARTED')
        self.network = pydivert.WinDivert(
            f'outbound and ip and tcp and (tcp.DstPort == {SERVER_PORT} or tcp.SrcPort == {port})',
            priority=123)
        try:
            self.network.open()
        except Exception as error:
            self.log('DRIVER_OPEN_FAILED', winerror=getattr(error, 'winerror', None),
                     error=str(error), traceback=traceback.format_exc(),
                     dll=file_info(dll_path), driver=file_info(driver_path))
            raise
        self.log('DRIVER_OPENED')
        self.phase = 'running'
        self.thread(self.accept)
        self.divert_worker = self.thread(self.divert)

    def standby(self):
        """Keep the elevated keyboard service; stop holds and new redirection."""
        self.state.enable(False)
        with self.lock:
            self.relay_attempts.clear()
            self.relay_window_end = None
            established = {(c['route']['remote'], c['route']['client_port'])
                           for c in self.connections.values() if c['established']}
            if self.redirector:
                self.redirector.pause_new_connections(established)
            pending = [sock for c in self.connections.values() if not c['established']
                       for sock in c['sockets']]
        # Existing connected relays forward the original bytes without holding;
        # incomplete attempts must not continue to trap game connection retries.
        for sock in pending:
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
        self.log('HELPER_STANDBY', established=len(established))

    def thread(self, function):
        def run():
            try:
                function()
            except Exception as error:
                if not self.closing and not self.stop.is_set():
                    self.log('ERROR', phase=self.phase, error=str(error),
                             winerror=getattr(error, 'winerror', None), traceback=traceback.format_exc())
                    try:
                        self.send(event='error', message=str(error),
                                  winerror=getattr(error, 'winerror', None), phase=self.phase)
                    except OSError:
                        pass
                    self.stop.set()
        thread = threading.Thread(target=run, daemon=True)
        thread.start()
        return thread

    def divert(self):
        while not self.divert_stop.is_set():
            packet = self.network.recv()
            changed = self.redirector.rewrite(packet)
            to_relay = changed and packet.dst_port == self.redirector.port
            if to_relay and packet.tcp.syn and not packet.tcp.ack:
                self.arm_relay_timeout((packet.src_addr, packet.src_port))
            sent = self.network.send(packet)
            if to_relay:
                self.log_first_client_data(packet, sent)
            if changed and packet.tcp and (packet.tcp.syn or packet.tcp.rst):
                hop = 'game_to_proxy' if to_relay else 'proxy_to_game'
                key = (hop, packet.src_addr, packet.src_port, packet.dst_addr,
                       packet.dst_port, bool(packet.tcp.syn), bool(packet.tcp.ack), bool(packet.tcp.rst))
                count = self.handshake_log_counts.get(key, 0)
                if count < 3:
                    if len(self.handshake_log_counts) >= 1024:
                        self.handshake_log_counts.clear()
                    self.handshake_log_counts[key] = count + 1
                    self.log('REFLECT_INJECTED', hop=hop, attempt=count+1,
                             source=[packet.src_addr, packet.src_port],
                             destination=[packet.dst_addr, packet.dst_port],
                             syn=bool(packet.tcp.syn), ack=bool(packet.tcp.ack),
                             rst=bool(packet.tcp.rst), sent_bytes=sent)

    def log_first_client_data(self, packet, sent):
        key = (packet.src_addr, packet.src_port)
        with self.lock:
            if key in self.client_data_seen:
                return
        # Record only the size, never the contents of the game packet.
        size = len(packet.payload or b'')
        if not size:
            return
        with self.lock:
            if len(self.client_data_seen) >= 512:
                self.client_data_seen.clear()
            self.client_data_seen.add(key)
        self.log('GAME_FIRST_TCP_PAYLOAD', remote=key[0], client_port=key[1],
                 payload_bytes=size, injected_bytes=sent)

    def accept(self):
        while not self.stop.is_set():
            try:
                client, peer = self.listener.accept()
            except socket.timeout:
                continue
            self.log('PROXY_ACCEPTED', peer=list(peer))
            route = self.redirector.original(peer)
            if route is None:
                self.log('PROXY_ROUTE_MISSING', peer=list(peer))
                client.close()
                continue
            self.log('PROXY_ROUTE_MATCHED', peer=list(peer), remote=route['remote'],
                     client_port=route['client_port'])
            self.thread(lambda c=client, r=route: self.connection(c, r))

    def connection(self, client, route):
        upstream = None
        ended = threading.Event()
        summary = {}
        position_after = time.time() * 1000
        with self.lock:
            # A disable can retire a route between accept() and this worker.
            if self.redirector.original((route['remote'], route['client_port'])) is None:
                client.close()
                return
            self.next_id += 1
            ident = self.next_id
            self.connections[ident] = {'holding': False, 'established': False, 'receiving': False,
                                       'position_after': position_after, 'parser_disabled': False,
                                       'route': route, 'sockets': [client]}
        def close_direction(sock):
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass

        first_end = {}
        end_lock = threading.Lock()

        def record_end(event, winerror=None):
            with end_lock:
                if not first_end:
                    first_end.update(first_end_event=event, first_end_winerror=winerror,
                                     helper_stopping=self.closing or self.stop.is_set())

        try:
            self.log('UPSTREAM_CONNECT_STARTED', connection=ident,
                     remote=route['remote'], remote_port=SERVER_PORT)
            upstream = socket.create_connection((route['remote'], SERVER_PORT), timeout=UPSTREAM_CONNECT_TIMEOUT)
            upstream.settimeout(10)
            client.settimeout(10)
            for sock in (client, upstream):
                sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            with self.lock:
                if self.redirector.original((route['remote'], route['client_port'])) is None:
                    return
                self.connections[ident]['sockets'].append(upstream)
                self.connections[ident]['established'] = True
            self.log('CONNECTED', connection=ident)
            connected_at = time.monotonic()
            gate = ConnectionGate(self.state, self.positions,
                                  lambda event, **fields: self.log(event, connection=ident, **fields),
                                  position_after)
            def frame_event(event, fields):
                self.log(event, direction='DL', connection=ident, **fields)
                if event == 'PASS_FRAME':
                    gate.forwarded(fields['index'])
                with self.lock:
                    if event == 'PARSER_DISABLED':
                        self.connections[ident]['parser_disabled'] = True
                    if event in ('HOLD_FRAME', 'HOLD_CANCELLED'):
                        self.connections[ident]['holding'] = event == 'HOLD_FRAME'
                if event == 'HOLD_FRAME':
                    self.state.hold_started()
                    gate.hold_started(fields)
                elif event == 'HOLD_CANCELLED':
                    gate.hold_ended()
                    if gate.bypass(fields['index']):
                        self.state.region_exited()
            def observe_frame(fields):
                return gate.observe(fields)

            download_received_seconds = None

            def download_raw_frame(fields):
                self.log('DL_FRAME_BYTES', direction='DL', connection=ident,
                         received_seconds=download_received_seconds, **fields)

            decoder = DownstreamFilter(gate.active, frame_event,
                                       frame_observer=observe_frame,
                                       raw_frame_event=download_raw_frame if self.diagnostic_log else None,
                                       bypass_frame=gate.bypass,
                                       trace_payload=self.diagnostic_log)
            download_offset = 0
            forwarded_offset = 0

            def capture_download(data):
                nonlocal download_offset, download_received_seconds
                with self.lock:
                    if not self.connections[ident]['receiving']:
                        self.connections[ident]['receiving'] = True
                        self.relay_attempts.clear()
                        self.relay_window_end = None
                if download_offset == 0:
                    self.log('UPSTREAM_FIRST_DATA', connection=ident, size=len(data),
                             wait_seconds=round(time.monotonic()-connected_at, 3))
                offset = download_offset
                download_offset += len(data)
                if not self.diagnostic_log:
                    return
                # Called once for every socket read, including bounded hold
                # read-ahead and manual release reads. Never log cached bytes twice.
                download_received_seconds = round(time.monotonic()-self.started, 6)
                self.log('DL_RECV', direction='DL', connection=ident,
                         received_seconds=download_received_seconds,
                         stream_offset=offset, payload_bytes=len(data),
                         holding=decoder.holding,
                         sha256=hashlib.sha256(data).hexdigest())

            def download_forwarded(size):
                nonlocal forwarded_offset
                offset = forwarded_offset
                forwarded_offset += size
                if not self.diagnostic_log:
                    return
                self.log('DL_FORWARD', direction='DL', connection=ident,
                         forwarded_seconds=round(time.monotonic()-self.started, 6),
                         stream_offset=offset, payload_bytes=size)

            revision = self.state.revision()
            def release_snapshot():
                nonlocal revision
                position_release = gate.tick(decoder)
                current = self.state.revision()
                if current == revision and not position_release:
                    return b''
                revision = current
                if position_release:
                    decoder.cancel_hold('normal_position_confirmed')
                output = release_received_snapshot(upstream, decoder,
                                                   on_receive=capture_download)
                self.log('RELEASE_SNAPSHOT', connection=ident, bytes=len(output), revision=current,
                         reason='normal_position_confirmed' if position_release else 'release_request')
                return output
            upload_received = 0
            upload_forwarded = 0
            upload_frames = 0
            upload_parser_disabled = False

            def upload():
                nonlocal upload_received, upload_forwarded, upload_frames, upload_parser_disabled
                received_seconds = None

                def upload_event(event, fields):
                    # Capture-only parser: its errors never disable weak networking.
                    self.log('UL_' + event, direction='UL', connection=ident,
                             received_seconds=received_seconds, **fields)
                    if event == 'PASS_FRAME':
                        gate.upload_frame(fields)

                def upload_raw_frame(fields):
                    self.log('UL_FRAME_BYTES', direction='UL', connection=ident,
                             received_seconds=received_seconds, **fields)

                # Never use parser output for forwarding. TCP receive boundaries
                # are logged as summaries. Raw capture is restricted to complete
                # xx0400/xx0000 frames, and never changes outgoing bytes.
                upload_decoder = DownstreamFilter(lambda: False, upload_event,
                                                  raw_frame_event=upload_raw_frame if self.diagnostic_log else None,
                                                  trace_payload=self.diagnostic_log)
                try:
                    while not self.stop.is_set() and not ended.is_set():
                        operation = 'CLIENT_SELECT'
                        ready, _, _ = select.select([client], [], [], 0.2)
                        if not ready:
                            continue
                        operation = 'CLIENT_RECV'
                        data = client.recv(65536)
                        if not data:
                            record_end('CLIENT_EOF')
                            operation = 'UPLOAD_PARSER'
                            upload_decoder.finish()
                            break
                        received_seconds = round(time.monotonic()-self.started, 6)
                        offset = upload_received
                        upload_received += len(data)
                        if self.diagnostic_log:
                            self.log('UL_RECV', direction='UL', connection=ident,
                                     received_seconds=received_seconds,
                                     stream_offset=offset, payload_bytes=len(data),
                                     sha256=hashlib.sha256(data).hexdigest())
                        # Arm any menu allowance before forwarding its request,
                        # so a fast server response cannot overtake the allowance.
                        operation = 'UPLOAD_PARSER'
                        upload_decoder.feed(data)
                        operation = 'SERVER_SEND'
                        upstream.sendall(data)
                        if upload_forwarded == 0:
                            self.log('CLIENT_FIRST_DATA_FORWARDED', connection=ident, size=len(data),
                                     wait_seconds=round(time.monotonic()-connected_at, 3))
                        upload_forwarded += len(data)
                except OSError as error:
                    record_end(f'{operation}_ERROR', getattr(error, 'winerror', error.errno))
                finally:
                    record_end('RELAY_STOPPED')
                    upload_frames = upload_decoder.index
                    upload_parser_disabled = upload_decoder.disabled
                    ended.set()
                    close_direction(upstream)

            def download_io(event, fields):
                record_end(event, fields.get('winerror'))
                self.log(event, direction='DL', connection=ident, **fields)

            uploader = threading.Thread(target=upload, daemon=True)
            uploader.start()
            try:
                pump_downstream(upstream, client, decoder,
                                lambda: self.stop.is_set() or ended.is_set(),
                                before_tick=release_snapshot,
                                on_receive=capture_download,
                                on_forward=download_forwarded,
                                on_io=download_io)
            except OSError as error:
                record_end('DOWNSTREAM_ERROR', getattr(error, 'winerror', error.errno))
                self.log('CONNECTION_ENDED', connection=ident, error=str(error))
            finally:
                record_end('RELAY_STOPPED')
                connected_ms = round((time.monotonic() - connected_at) * 1000)
                ended.set()
                close_direction(client)
                close_direction(upstream)
                uploader.join(timeout=1)
                summary = dict(first_end, connected_ms=connected_ms,
                               dl_received_bytes=download_offset, dl_forwarded_bytes=forwarded_offset,
                               dl_frames=decoder.index, dl_parser_disabled=decoder.disabled,
                               ul_received_bytes=upload_received, ul_forwarded_bytes=upload_forwarded,
                               ul_frames=upload_frames, ul_parser_disabled=upload_parser_disabled,
                               upload_finished=not uploader.is_alive())
        except OSError as error:
            self.log('CONNECT_FAILED', connection=ident, error=str(error),
                     winerror=getattr(error, 'winerror', None), remote=route['remote'])
        finally:
            for sock in (client, upstream):
                if sock:
                    sock.close()
            with self.lock:
                self.connections.pop(ident, None)
                self.client_data_seen.discard((route['remote'], route['client_port']))
            self.log('DISCONNECTED', connection=ident, **summary)

    def run(self):
        self.control.settimeout(0.1)
        pending = b''
        last_status = 0
        while not self.stop.is_set():
            try:
                data = self.control.recv(16384)
                if not data:
                    return
                pending += data
                if len(pending) > 65536:
                    raise ValueError('Control message too large')
                while b'\n' in pending:
                    line, pending = pending.split(b'\n', 1)
                    cmd = json.loads(line)
                    kind = cmd.get('command')
                    if kind == 'configure':
                        self.hotkeys.configure(cmd['hotkeys'], cmd['hotkeys_suspended'], cmd['hotkey_revision'])
                        self.state.configure(cmd['maximum'])
                    elif kind == 'enable':
                        if cmd['enabled'] is True:
                            self.state.enable(True)
                            self.open_network()
                        else:
                            self.standby()
                        self.enabled_request_id = int(cmd.get('request_id', 0))
                    elif kind == 'release_all':
                        self.state.release_all()
                    elif kind == 'position':
                        self.positions.update(cmd['sample'])
                    elif kind == 'shutdown':
                        return
                    else:
                        raise ValueError('Unknown command')
                    if kind != 'position':
                        self.log('CONTROL', **cmd)
            except socket.timeout:
                pass
            if not self.stop.is_set():
                self.check_relay_timeout()
            if self.stop.is_set():
                break
            self.state.tick()
            now = time.monotonic()
            if now - last_status >= 0.2:
                last_status = now
                with self.lock:
                    holding = sum(c['holding'] for c in self.connections.values())
                    receiving = [c for c in self.connections.values() if c['receiving']]
                    active = len(receiving)
                    connecting = len(self.connections) - active
                    supported = [c for c in receiving if not c['parser_disabled']]
                    automatic_ready = self.state.active() and any(
                        self.positions.has_position_since(c['position_after']) for c in supported)
                self.send(event='state', active=active, connecting=connecting, holding=holding,
                          automatic_ready=automatic_ready, transparent_only=bool(active and not supported),
                          enabled_request_id=self.enabled_request_id, **self.state.snapshot())

    def cleanup_error(self, step, error):
        # Cleanup diagnostics must never prevent the remaining resources closing.
        try:
            self.log('CLEANUP_ERROR', step=step, error=str(error))
        except Exception:
            pass

    def cleanup(self, step, action):
        try:
            action()
        except Exception as error:
            self.cleanup_error(step, error)

    def close(self):
        with self.lock:
            if self.closed:
                return
            self.closed = self.closing = True
        # Release original bytes before dismantling the relay; no cross-connection replay.
        self.state.enable(False)
        if self.redirector:
            self.redirector.stop_accepting()
        time.sleep(0.6)
        self.stop.set()
        with self.lock:
            for connection in list(self.connections.values()):
                for sock in connection['sockets']:
                    try:
                        sock.shutdown(socket.SHUT_RDWR)
                    except OSError:
                        pass
        if self.listener:
            self.cleanup('listener', self.listener.close)
        if self.divert_worker:
            # Keep existing routes alive through TCP close before removing
            # redirection. New connections already bypass the relay.
            time.sleep(0.2)
        self.divert_stop.set()
        self.cleanup('redirector', lambda: close_divert(self.network, self.cleanup_error))
        if self.divert_worker:
            self.cleanup('receiver', lambda: self.divert_worker.join(timeout=2))
        driver_error = None
        if self.driver_attempted:
            try:
                unload_driver(self.log)
            except Exception as error:
                driver_error = str(error)
                self.cleanup_error('driver_unload', error)
        try:
            self.send(event='shutdown_complete', driver_unloaded=driver_error is None,
                      message=driver_error)
        except OSError:
            pass  # Parent exit still runs this cleanup on control-socket EOF.
        # Daemon connection workers may still finish logging during interpreter exit.
        self.cleanup('control', self.control.close)
        if self.mutex:
            def close_mutex():
                kernel = ctypes.WinDLL('kernel32', use_last_error=True)
                kernel.CloseHandle.argtypes = [ctypes.c_void_p]
                kernel.CloseHandle(self.mutex)
                self.mutex = None
            self.cleanup('mutex', close_mutex)
        if self.logger:
            self.logger.close()
