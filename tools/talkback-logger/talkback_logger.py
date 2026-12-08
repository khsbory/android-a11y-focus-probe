"""Local TalkBack speech recorder; Python standard library only.

Follows `adb logcat` of one connected Android phone (TalkBack log output level
VERBOSE) and appends every phrase TalkBack asks the speech engine to speak to
one text file per day: logs/YYYY-MM-DD.txt (the date comes from the phone log
time). Each line is `HH:MM:SS spoken phrase`.

Nothing is sent anywhere; records stay on this computer. Records can contain
private text from any app, so treat the logs folder as sensitive.

Usage:
    python talkback_logger.py                       # live mode, runs until stopped
    python talkback_logger.py --replay FILE --out OUT_DIR [--today YYYY-MM-DD]

Environment (live mode):
    ADB_PATH        adb executable (default: `adb` found on PATH)
    ANDROID_SERIAL  the one device to follow (required if several are attached)
    TALKBACK_ADB / TALKBACK_SERIAL are accepted as fallbacks for older setups.
"""
import argparse
import datetime as dt
from pathlib import Path
import re
import collections
import json
import logging
import os
import shutil
import sys
import subprocess
import threading
from logging.handlers import RotatingFileHandler

RETRY_SECONDS = 5
WATCH_SECONDS = 10
ADB_TIMEOUT = 10
NO_WINDOW = getattr(subprocess, 'CREATE_NO_WINDOW', 0)

LOG = logging.getLogger('talkback_logger')

# `adb logcat -v time -v year` prints `YYYY-MM-DD HH:MM:SS.mmm`; plain `-v time` omits the year.
# Both are accepted so saved logs from either format can be replayed.
LINE_RE = re.compile(r'^(?:(\d{4})-)?(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)\.(\d{3}) [VDIWEF]/(.*)$')
# In -v time, the tag ends at the PID, not at a colon within the tag.
LIVE_TALKBACK_TAG_RE = re.compile(r'^talkback[^\r\n]*?\(\s*\d+\):')
# The utterance id may or may not be followed by more fields (`, queueMode=...`).
SPEAK_RE = re.compile(r'Speaking fragment text="(.*)", utteranceId=([^\s,]+)')
HEAD_RE = re.compile(r'Speaking fragment text="(.*)$')


class Parser:
    def __init__(self, today=None):
        self.today = today
        self.pending = None

    def timestamp(self, match):
        today = self.today or dt.date.today()
        parts = list(map(int, match.groups()[1:7]))
        if match[1]:
            # The phone printed the year; trust it. Invalid dates raise ValueError.
            year = int(match[1])
        else:
            boundary = dt.datetime.combine(today, dt.time(12)) + dt.timedelta(days=2)
            # Compare month/day before construction so last year's leap day works.
            year = today.year
            if tuple(parts) > (boundary.month, boundary.day, boundary.hour, boundary.minute, boundary.second, boundary.microsecond // 1000) and boundary.year == today.year:
                year -= 1
        stamp = dt.datetime(year, *parts[:5], parts[5] * 1000)
        return stamp.strftime('%Y-%m-%d %H:%M:%S.') + '%03d' % parts[5]

    def flush(self):
        if self.pending is None:
            return []
        stamp, prefix, fragment = self.pending
        self.pending = None
        text = ' '.join(HEAD_RE.search(fragment)[1].split())
        return [(stamp, 'partial', text + ' [partial]')] if text else []

    def feed(self, line):
        result = []
        match = LINE_RE.match(line)
        if not match:
            return self.flush()
        try:
            stamp = self.timestamp(match)
        except ValueError:
            return self.flush()
        body = match[8]
        marker = 'Speaking fragment text="'
        if self.pending:
            old_stamp, prefix, fragment = self.pending
            if body.startswith(prefix) and marker not in body:
                fragment += ' ' + body[len(prefix):]
                speech = SPEAK_RE.search(fragment)
                if speech:
                    self.pending = None
                    text = ' '.join(speech[1].split())
                    return [(old_stamp, speech[2], text)] if text else []
                self.pending = (old_stamp, prefix, fragment)
                return []
            result.extend(self.flush())
        speech = SPEAK_RE.search(body)
        if speech:
            text = ' '.join(speech[1].split())
            if text:
                result.append((stamp, speech[2], text))
        elif marker in body:
            index = body.index(marker)
            self.pending = (stamp, body[:index], body[index:])
        return result


class Store:
    def __init__(self, folder, state_path=None):
        self.folder = Path(folder)
        self.folder.mkdir(parents=True, exist_ok=True)
        self.state_path = Path(state_path) if state_path else self.folder / 'logger-state.json'
        self.state = {'last_ts': '', 'last_keys': [], 'last_date': ''}
        self.handle = None
        self.open_date = None
        self.recent = collections.deque()
        self.recent_set = set()
        self.dirty = False
        self.pending_write = None
        try:
            state = json.loads(self.state_path.read_text(encoding='utf-8'))
            assert isinstance(state, dict)
            assert isinstance(state['last_ts'], str)
            assert re.fullmatch(r'\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3}', state['last_ts'])
            dt.datetime.strptime(state['last_ts'], '%Y-%m-%d %H:%M:%S.%f')
            assert isinstance(state['last_keys'], list) and all(isinstance(k, str) for k in state['last_keys'])
            assert state['last_date'] == state['last_ts'][:10]
            self.state = state
        except (OSError, ValueError, KeyError, TypeError, AssertionError):
            LOG.warning('state missing or invalid; starting fresh')

    def save(self):
        temporary = self.state_path.with_name(self.state_path.name + '.tmp')
        with temporary.open('w', encoding='utf-8', newline='\n') as output:
            json.dump(self.state, output, ensure_ascii=False)
            output.write('\n')
            output.flush()
        os.replace(temporary, self.state_path)
        self.dirty = False

    def write(self, record):
        if self.pending_write:
            self.complete_pending()
        if self.dirty:
            self.save()
        stamp, utterance, text = record
        key = utterance + '|' + text
        second_key = (stamp[:19], utterance, text)
        last = self.state['last_ts']
        if stamp < last or (stamp == last and key in self.state['last_keys']) or second_key in self.recent_set:
            return False
        date = stamp[:10]
        if date != self.open_date:
            if self.handle:
                self.handle.close()
                self.handle = None
            self.handle = (self.folder / (date + '.txt')).open('a', encoding='utf-8', newline='\n')
            self.open_date = date
        self.handle.write(stamp[11:19] + ' ' + text + '\n')
        self.pending_write = record
        self.complete_pending()
        return True

    def complete_pending(self):
        stamp, utterance, text = self.pending_write
        key = utterance + '|' + text
        second_key = (stamp[:19], utterance, text)
        last = self.state['last_ts']
        date = stamp[:10]
        self.handle.flush()
        self.state = {'last_ts': stamp, 'last_keys': self.state['last_keys'] + [key] if stamp == last else [key], 'last_date': date}
        self.recent.append(second_key)
        self.recent_set.add(second_key)
        if len(self.recent) > 500:
            self.recent_set.remove(self.recent.popleft())
        self.dirty = True
        self.pending_write = None
        self.save()

    def __enter__(self):
        return self

    def __exit__(self, *_):
        try:
            if self.pending_write:
                self.complete_pending()
            if self.dirty:
                self.save()
        finally:
            if self.handle:
                self.handle.close()


def devices(adb):
    result = subprocess.run([adb, 'devices'], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                            timeout=ADB_TIMEOUT, creationflags=NO_WINDOW, check=True)
    lines = result.stdout.decode('utf-8', 'replace').splitlines()
    return [parts[0] for line in lines[1:] if len(parts := line.split()) >= 2 and parts[1] == 'device']


def watch_device(adb, serial, child, done):
    while not done.wait(WATCH_SECONDS):
        try:
            if serial not in devices(adb):
                LOG.info('device detached')
                if child.poll() is None:
                    child.kill()
                return
        except Exception:
            LOG.warning('device check failed')
            # Break a potentially wedged stream, then let the outer loop retry.
            if child.poll() is None:
                try:
                    child.kill()
                except OSError:
                    pass
            return


def write_records(store, records, stopping):
    for record in records:
        while not stopping.is_set():
            try:
                store.write(record)
                break
            except Exception:
                LOG.error('record write failed; will retry')
                stopping.wait(RETRY_SECONDS)


def collect(adb, serial, store, stopping, today=None):
    done = threading.Event()
    parser = Parser(today)
    monitor = None
    monitor_started = False
    child = subprocess.Popen([adb, '-s', serial, 'logcat', '-v', 'time', '-v', 'year'],
                             stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, creationflags=NO_WINDOW)
    try:
        monitor = threading.Thread(target=watch_device, args=(adb, serial, child, done), daemon=True)
        monitor.start()
        monitor_started = True
        while not stopping.is_set():
            raw = child.stdout.readline()
            if not raw:
                break
            try:
                line = raw.decode('utf-8', 'replace').rstrip('\r\n')
                match = LINE_RE.match(line)
                if not match or not LIVE_TALKBACK_TAG_RE.match(match[8]):
                    continue
                records = parser.feed(line)
                write_records(store, records, stopping)
            except Exception:
                LOG.warning('input line processing failed')
    finally:
        done.set()
        try:
            write_records(store, parser.flush(), stopping)
        finally:
            try:
                if child.poll() is None:
                    try:
                        child.kill()
                    except OSError:
                        pass
                child.wait(timeout=ADB_TIMEOUT)
            finally:
                try:
                    child.stdout.close()
                finally:
                    if monitor_started:
                        monitor.join(timeout=ADB_TIMEOUT + 1)
                    LOG.info('logcat stream ended; will retry')


def configure_logging(folder, console=False):
    Path(folder).mkdir(parents=True, exist_ok=True)
    handler = RotatingFileHandler(Path(folder) / 'logger-run.log', maxBytes=1048576,
                                  backupCount=1, encoding='utf-8')
    handler.setFormatter(logging.Formatter('%(asctime)s %(levelname)s %(message)s'))
    LOG.addHandler(handler)
    if console:
        stream = logging.StreamHandler(sys.stderr)
        stream.setFormatter(handler.formatter)
        LOG.addHandler(stream)
    LOG.setLevel(logging.INFO)
    LOG.propagate = False


def run_live(adb, preferred, store, stopping):
    while not stopping.is_set():
        try:
            available = devices(adb)
            serial = None
            if preferred:
                serial = preferred if preferred in available else None
            elif len(available) == 1:
                serial = available[0]
            elif len(available) > 1:
                # Never guess which phone to record when several are attached.
                LOG.warning('multiple devices connected; set ANDROID_SERIAL to choose one')
            if serial:
                preferred = serial  # do not switch phones during reconnects
                LOG.info('device connected: %s', serial)
                collect(adb, serial, store, stopping)
        except Exception:
            LOG.warning('connection or stream failed; will retry')
        stopping.wait(RETRY_SECONDS)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--replay', type=Path)
    cli.add_argument('--out', type=Path, default=Path(__file__).resolve().parent / 'logs')
    cli.add_argument('--state', type=Path, help='state file path (default: logger-state.json inside --out)')
    cli.add_argument('--today', type=dt.date.fromisoformat)
    cli.add_argument('--console', action='store_true', help='also write the run log to stderr')
    args = cli.parse_args()
    if args.today and not args.replay:
        cli.error('--today requires --replay')
    if args.replay and args.out.resolve() == (Path(__file__).resolve().parent / 'logs').resolve():
        cli.error('--replay requires a separate --out directory')
    configure_logging(args.out, args.console)
    LOG.info('logger started (pid %s)', os.getpid())
    if args.replay:
        parser = Parser(args.today)
        with Store(args.out, args.state) as store, args.replay.open('rb') as source:
            for raw in source:
                for record in parser.feed(raw.decode('utf-8', 'replace').rstrip('\r\n')):
                    store.write(record)
            for record in parser.flush():
                store.write(record)
    else:
        adb = os.environ.get('ADB_PATH') or os.environ.get('TALKBACK_ADB') or shutil.which('adb')
        if not adb:
            LOG.error('adb not found; set ADB_PATH or update PATH')
            raise SystemExit(1)
        serial = os.environ.get('ANDROID_SERIAL') or os.environ.get('TALKBACK_SERIAL') or None
        with Store(args.out, args.state) as store:
            try:
                run_live(adb, serial, store, threading.Event())
            except KeyboardInterrupt:
                LOG.info('logger stopped')

if __name__ == '__main__':
    main()
