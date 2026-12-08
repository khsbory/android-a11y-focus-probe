"""Synthetic-only tests. No device access or external packages."""
import datetime as dt
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
import atexit
import shutil
import tempfile

# Synthetic output goes to a fresh temp folder (set TALKBACK_TEST_DIR to choose the parent)
# and is removed when the run ends.
SCRATCH = Path(tempfile.mkdtemp(prefix='talkback-tests-', dir=os.environ.get('TALKBACK_TEST_DIR') or None))
atexit.register(shutil.rmtree, SCRATCH, ignore_errors=True)

class ReplayTests(unittest.TestCase):
    def test_01_single_line_cli(self):
        folder = SCRATCH / 'single'
        folder.mkdir(parents=True, exist_ok=True)
        source = folder / 'input.log'
        source.write_text('10-21 10:11:12.345 V/talkback: SpeechControllerImpl(1): Speaking fragment text="sample menu", utteranceId=talkback_1, x\n', encoding='utf-8')
        result = subprocess.run([sys.executable, '-X', 'utf8', str(ROOT / 'talkback_logger.py'), '--replay', str(source), '--out', str(folder / 'out'), '--today', '2026-10-21'], capture_output=True)
        self.assertEqual(result.returncode, 0, 'Replay CLI must exist and succeed')
        self.assertEqual((folder / 'out/2026-10-21.txt').read_bytes(), b'10:11:12 sample menu\n')

    def test_02_cli_acceptance_and_second_run(self):
        folder = SCRATCH / 'acceptance'
        folder.mkdir()
        source = folder / 'input.log'
        head = ' V/talkback: SpeechControllerImpl(1): '
        rows = [
            '12-31 23:59:58.001' + head + 'Speaking fragment text="menu "quoted"", utteranceId=a, x',
            '12-31 23:59:59.001' + head + 'Speaking fragment text="long',
            '12-31 23:59:59.001' + head + 'second',
            '12-31 23:59:59.001' + head + 'third", utteranceId=b, x',
            '01-01 00:00:00.001' + head + 'Speaking fragment text="new day", utteranceId=c, x',
            '12-31 22:00:00.001' + head + 'Speaking fragment text="past", utteranceId=d, x',
            '01-01 00:00:01.001' + head + 'Speaking fragment text="cut off',
        ]
        source.write_text('\n'.join(rows) + '\n', encoding='utf-8')
        command = [sys.executable, '-X', 'utf8', str(ROOT / 'talkback_logger.py'), '--replay', str(source), '--out', str(folder / 'out'), '--today', '2027-01-01']
        for attempt in range(2):
            result = subprocess.run(command, capture_output=True)
            self.assertEqual(result.returncode, 0)
            self.assertEqual(result.stdout, b'')
            self.assertEqual((folder / 'out/2026-12-31.txt').read_bytes(), b'23:59:58 menu "quoted"\n23:59:59 long second third\n')
            self.assertEqual((folder / 'out/2027-01-01.txt').read_bytes(), b'00:00:00 new day\n00:00:01 cut off [partial]\n')

class ParserTests(unittest.TestCase):
    def test_multiline_quotes_and_partial(self):
        sys.path.insert(0, str(ROOT))
        import talkback_logger as app
        parser = app.Parser(dt.date(2026, 10, 21))
        prefix = '10-21 12:00:00.123 V/talkback: SpeechControllerImpl(1): '
        self.assertEqual(parser.feed(prefix + 'Speaking fragment text="first "quote"'), [])
        self.assertEqual(parser.feed(prefix + 'next", utteranceId=talkback_2, x'), [('2026-10-21 12:00:00.123', 'talkback_2', 'first "quote" next')])
        self.assertEqual(parser.feed(prefix + 'Speaking fragment text="unfinished'), [])
        self.assertEqual(parser.flush(), [('2026-10-21 12:00:00.123', 'partial', 'unfinished [partial]')])

    def test_year_leap_invalid_blank_and_head_switch(self):
        import talkback_logger as app
        parser = app.Parser(dt.date(2025, 1, 1))
        def line(date, body, head='talkback: '):
            return date + ' 12:00:00.000 V/' + head + body
        self.assertEqual(parser.feed(line('02-29', 'Speaking fragment text="leap", utteranceId=l, x'))[0][0], '2024-02-29 12:00:00.000')
        self.assertEqual(parser.feed(line('02-30', 'Speaking fragment text="invalid", utteranceId=x, x')), [])
        self.assertEqual(parser.feed(line('01-01', 'Speaking fragment text="  \t ", utteranceId=x, x')), [])
        parser.feed(line('01-01', 'Speaking fragment text="one'))
        result = parser.feed(line('01-01', 'Speaking fragment text="two", utteranceId=t, x'))
        self.assertEqual([item[2] for item in result], ['one [partial]', 'two'])
        parser.feed(line('01-01', 'Speaking fragment text="three'))
        self.assertEqual(parser.feed(line('01-01', 'noise', 'other: '))[0][2], 'three [partial]')

    def test_noon_future_boundary_milliseconds(self):
        import talkback_logger as app
        parser = app.Parser(dt.date(2026, 10, 21))
        for millis, expected in [('000', '2026'), ('001', '2025')]:
            row = '10-23 12:00:00.' + millis + ' V/talkback: Speaking fragment text="synthetic", utteranceId=x, x'
            self.assertEqual(parser.feed(row)[0][0][:4], expected)

class StorageTests(unittest.TestCase):
    def test_restart_timestamp_keys_recent_and_rotation(self):
        import talkback_logger as app
        folder = SCRATCH / 'storage'
        with app.Store(folder) as store:
            self.assertTrue(store.write(('2026-12-31 23:59:59.100', 'a', 'alpha')))
            self.assertFalse(store.write(('2026-12-31 23:59:59.101', 'a', 'alpha')))
            self.assertTrue(store.write(('2026-12-31 23:59:59.100', 'b', 'beta')))
        with app.Store(folder) as store:
            self.assertFalse(store.write(('2026-12-31 23:59:59.100', 'b', 'beta')))
            self.assertFalse(store.write(('2026-12-30 12:00:00.000', 'c', 'past')))
            self.assertTrue(store.write(('2027-01-01 00:00:00.000', 'd', 'new day')))
        self.assertEqual((folder / '2026-12-31.txt').read_bytes(), b'23:59:59 alpha\n23:59:59 beta\n')
        self.assertEqual((folder / '2027-01-01.txt').read_bytes(), b'00:00:00 new day\n')

    def test_corrupt_state_save_retry_and_read_sharing(self):
        import talkback_logger as app
        from unittest.mock import patch
        folder = SCRATCH / 'corrupt'
        folder.mkdir()
        (folder / 'logger-state.json').write_bytes(b'\xffbad')
        with self.assertLogs(app.LOG, level='WARNING'), app.Store(folder) as store:
            record = ('2026-10-21 12:00:00.000', 'a', 'synthetic')
            with patch.object(app.os, 'replace', side_effect=PermissionError('synthetic')):
                with self.assertRaises(PermissionError):
                    store.write(record)
            self.assertFalse(store.write(record))
            with (folder / '2026-10-21.txt').open('rb') as reader:
                self.assertEqual(reader.read(), b'12:00:00 synthetic\n')
        with app.Store(folder) as store:
            self.assertFalse(store.write(record))

    def test_flush_failure_retries_without_appending_again(self):
        import talkback_logger as app
        from unittest.mock import Mock
        folder = SCRATCH / 'flushfailure'
        with app.Store(folder) as store:
            store.write(('2026-10-21 12:00:00.000', 'a', 'first'))
            real = store.handle
            wrapper = Mock(wraps=real)
            wrapper.flush.side_effect = [OSError('synthetic'), None]
            store.handle = wrapper
            record = ('2026-10-21 12:00:01.000', 'b', 'second')
            with self.assertRaises(OSError):
                store.write(record)
            store.write(record)
            real.flush()
            self.assertEqual((folder / '2026-10-21.txt').read_bytes(), b'12:00:00 first\n12:00:01 second\n')

    def test_recent_set_is_bounded(self):
        import talkback_logger as app
        with app.Store(SCRATCH / 'bounded') as store:
            for index in range(501):
                store.write(('2026-10-21 12:00:00.000', str(index), 'synthetic'))
            self.assertEqual(len(store.recent_set), 500)
            self.assertEqual(len(store.recent), 500)

class DeviceTests(unittest.TestCase):
    def test_devices_watchdog_and_stream_cleanup(self):
        import talkback_logger as app
        from unittest.mock import patch, Mock
        import io
        import threading
        devices = b'List of devices attached\r\na\tdevice\r\nb\toffline\r\nc\tunauthorized\r\nd\tdevice\r\n'
        with patch.object(app.subprocess, 'run', return_value=Mock(stdout=devices)):
            self.assertEqual(app.devices('adb'), ['a', 'd'])
        child = Mock()
        child.stdout = io.BytesIO(
            b'10-21 12:00:00.000 V/talkback: SpeechControllerImpl(1): Speaking fragment text="synthetic\n'
            b'10-21 12:00:00.001 V/Other(7): Speaking fragment text="reject me", utteranceId=other, x\n'
            b'10-21 12:00:00.002 V/talkback: SpeechControllerImpl(1): continuation", utteranceId=a, x\n'
            b'10-21 12:00:00.003 V/talkback: SpeechControllerImpl(1): Speaking fragment text="synthetic continuation", utteranceId=a, x\n'
            b'10-21 12:00:01.000 V/talkback(1): Speaking fragment text="unfinished\n'
        )
        child.poll.return_value = None
        with app.Store(SCRATCH / 'stream') as store:
            with patch.object(app.subprocess, 'Popen', return_value=child) as popen:
                app.collect('adb', 'a', store, threading.Event(), today=dt.date(2026, 10, 21))
                self.assertEqual((SCRATCH / 'stream/2026-10-21.txt').read_bytes(),
                                 b'12:00:00 synthetic continuation\n12:00:01 unfinished [partial]\n')
                self.assertEqual(popen.call_args.args[0], ['adb', '-s', 'a', 'logcat', '-v', 'time', '-v', 'year'])
                child.kill.assert_called_once()
                child.wait.assert_called()
        child.reset_mock()
        event = Mock()
        event.wait.side_effect = [False, True]
        with patch.object(app, 'devices', return_value=[]):
            app.watch_device('adb', 'a', child, event)
        child.kill.assert_called_once()

    def test_cleanup_on_monitor_start_and_wait_failures(self):
        import talkback_logger as app
        from unittest.mock import patch, Mock
        import io
        import threading
        for start_error in [True, False]:
            child = Mock()
            child.poll.return_value = None
            child.stdout = io.BytesIO(b'')
            child.wait.side_effect = app.subprocess.TimeoutExpired('synthetic', 1)
            monitor = Mock()
            if start_error:
                monitor.start.side_effect = RuntimeError('synthetic')
            with app.Store(SCRATCH / ('cleanup' + str(start_error))) as store:
                with patch.object(app.subprocess, 'Popen', return_value=child), patch.object(app.threading, 'Thread', return_value=monitor):
                    with self.assertRaises((RuntimeError, app.subprocess.TimeoutExpired)):
                        app.collect('adb', 'a', store, threading.Event())
                child.kill.assert_called()
                self.assertTrue(child.stdout.closed)
                if not start_error:
                    monitor.join.assert_called()

    def test_outer_loop_recovers_after_stream_error(self):
        import talkback_logger as app
        from unittest.mock import patch, Mock
        stop = Mock()
        stop.is_set.side_effect = [False, False, False, True]
        stop.wait.return_value = False
        with app.Store(SCRATCH / 'retry') as store:
            with patch.object(app, 'devices', side_effect=[[], ['phone'], ['phone']]), patch.object(app, 'collect', side_effect=[OSError('synthetic'), None]) as stream:
                app.run_live('adb', 'phone', store, stop)
                self.assertEqual(stream.call_count, 2)
                self.assertEqual(stop.wait.call_count, 3)

    def test_four_digit_year_is_trusted(self):
        import talkback_logger as app
        # `-v year` output: the phone year wins over the year inferred from "today".
        parser = app.Parser(dt.date(2027, 6, 1))
        row = '2026-12-31 23:59:59.500 V/talkback: SpeechControllerImpl(1): Speaking fragment text="synthetic", utteranceId=y, x'
        self.assertEqual(parser.feed(row), [('2026-12-31 23:59:59.500', 'y', 'synthetic')])
        self.assertEqual(parser.feed(row.replace('2026-12-31', '2026-02-30')), [])

    def test_state_option_and_any_tag_replay(self):
        folder = SCRATCH / 'stateopt'
        folder.mkdir()
        source = folder / 'input.log'
        source.write_text('10-09 08:53:20.230 I/Speech( 100): Speaking fragment text="synthetic", utteranceId=u0\n', encoding='utf-8')
        state = folder / 'custom.state.json'
        result = subprocess.run([sys.executable, '-X', 'utf8', str(ROOT / 'talkback_logger.py'), '--replay', str(source), '--out', str(folder / 'out'), '--state', str(state), '--today', '2026-10-09'], capture_output=True)
        self.assertEqual(result.returncode, 0)
        self.assertEqual((folder / 'out/2026-10-09.txt').read_bytes(), b'08:53:20 synthetic\n')
        self.assertTrue(state.exists())
        self.assertFalse((folder / 'out/logger-state.json').exists())

    def test_env_fallbacks_and_precedence(self):
        import talkback_logger as app
        from unittest.mock import patch
        folder = SCRATCH / 'envorder'
        for env, expected in [({'ADB_PATH': 'primary', 'TALKBACK_ADB': 'legacy', 'ANDROID_SERIAL': 'p', 'TALKBACK_SERIAL': 'l'}, ('primary', 'p')),
                              ({'ADB_PATH': '', 'TALKBACK_ADB': 'legacy', 'ANDROID_SERIAL': '', 'TALKBACK_SERIAL': 'l'}, ('legacy', 'l')),
                              ({'ADB_PATH': '', 'TALKBACK_ADB': '', 'ANDROID_SERIAL': '', 'TALKBACK_SERIAL': ''}, ('synthetic-adb', None))]:
            with patch.object(sys, 'argv', ['talkback_logger.py', '--out', str(folder)]), patch.object(app.shutil, 'which', return_value='synthetic-adb'), patch.dict(os.environ, env), patch.object(app, 'run_live') as live:
                app.main()
                self.assertEqual(live.call_args.args[:2], expected)
        for handler in app.LOG.handlers[:]:
            handler.close()
            app.LOG.removeHandler(handler)

    def test_multiple_devices_without_serial_are_not_recorded(self):
        import talkback_logger as app
        from unittest.mock import patch, Mock
        stop = Mock()
        stop.is_set.side_effect = [False, True]
        stop.wait.return_value = False
        with app.Store(SCRATCH / 'multi') as store:
            with patch.object(app, 'devices', return_value=['one', 'two']), patch.object(app, 'collect') as stream:
                with self.assertLogs(app.LOG, level='WARNING'):
                    app.run_live('adb', None, store, stop)
                stream.assert_not_called()

    def test_single_device_is_pinned_across_reconnects(self):
        import talkback_logger as app
        from unittest.mock import patch, Mock
        stop = Mock()
        stop.is_set.side_effect = [False, False, True]
        stop.wait.return_value = False
        with app.Store(SCRATCH / 'pinned') as store:
            with patch.object(app, 'devices', side_effect=[['one'], ['one', 'two']]), patch.object(app, 'collect') as stream:
                app.run_live('adb', None, store, stop)
                self.assertEqual([call.args[1] for call in stream.call_args_list], ['one', 'one'])

    def test_logging_rotation_configuration(self):
        import talkback_logger as app
        app.configure_logging(SCRATCH / 'logging')
        handler = app.LOG.handlers[-1]
        self.assertEqual(handler.maxBytes, 1048576)
        self.assertEqual(handler.backupCount, 1)
        self.assertEqual(handler.encoding, 'utf-8')
        handler.close()
        app.LOG.removeHandler(handler)

    def test_main_live_dispatch(self):
        import talkback_logger as app
        from unittest.mock import patch
        folder = SCRATCH / 'mainlive'
        with patch.object(sys, 'argv', ['talkback_logger.py', '--out', str(folder)]), patch.object(app.shutil, 'which', return_value='synthetic-adb'), patch.dict(os.environ, {'ADB_PATH': '', 'TALKBACK_ADB': '', 'ANDROID_SERIAL': 'preferred', 'TALKBACK_SERIAL': ''}), patch.object(app, 'run_live') as live:
            app.main()
            self.assertEqual(live.call_args.args[:2], ('synthetic-adb', 'preferred'))
        for handler in app.LOG.handlers[:]:
            handler.close()
            app.LOG.removeHandler(handler)

if __name__ == '__main__':
    unittest.main()
