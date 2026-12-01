"""One-time, loopback-only browser setup. Printer secrets never leave this host."""
import html
import ipaddress
from pathlib import Path
import re
import time
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs
import uuid

import httpx

from .cloud import Cloud, DEFAULT_ORIGIN, https_origin
from .collector import BAMBU_CA, Collector


SETUP_STYLE = Path(__file__).with_name('setup.css').read_text(encoding='utf-8')
DOCKER_GUIDE = 'https://github.com/danohn/airkeep/blob/main/docs/docker-deployment.md'


@dataclass(repr=False)
class PrinterSettings:
    printer_ip: str
    printer_serial: str
    printer_code: str = field(repr=False)
    ca_path: Path = BAMBU_CA

    @classmethod
    def validate(cls, fields):
        address = ipaddress.ip_address(fields['printer_ip'].strip())
        local = (ipaddress.ip_network('10.0.0.0/8'), ipaddress.ip_network('172.16.0.0/12'),
                 ipaddress.ip_network('192.168.0.0/16'), ipaddress.ip_network('169.254.0.0/16'),
                 ipaddress.ip_network('fc00::/7'), ipaddress.ip_network('fe80::/10'))
        if not any(address in network for network in local):
            raise ValueError('Enter the printer’s private LAN IP address.')
        serial = fields['printer_serial'].strip()
        code = fields['printer_code'].strip()
        if not re.fullmatch(r'[A-Za-z0-9]{8,32}', serial):
            raise ValueError('Enter the serial shown in printer settings.')
        if not re.fullmatch(r'[A-Za-z0-9]{8}', code):
            raise ValueError('Enter the eight-character LAN access code.')
        return cls(str(address), serial, code)

    def private_config(self):
        return {'printer_ip': self.printer_ip, 'printer_serial': self.printer_serial, 'printer_code': self.printer_code}


class DiscardReadings:
    def save_reading(self, reading):
        pass


def test_printer(settings, timeout=12):
    collector = Collector(settings, DiscardReadings())
    try:
        collector.start()
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if collector.connected:
                return True
            time.sleep(0.1)
        return False
    except (OSError, ValueError):
        return False
    finally:
        collector.stop()


class Setup:
    def __init__(self, spool, port, printer_test=test_printer, cloud_factory=Cloud):
        self.spool = spool
        self.origin = f'http://127.0.0.1:{port}'
        self.printer_test, self.cloud_factory = printer_test, cloud_factory
        self.destination = None
        self.printer = None
        self.cloud = None
        self.enrollment = None
        self.message = ''
        self.completed_at = None
        self.installation_id = uuid.uuid4().hex
        self.interval = 5
        self.next_poll = 0

    def tick(self):
        if not self.enrollment or self.completed_at is not None:
            return
        now = time.monotonic()
        if now >= self.expires_at:
            self.enrollment = None
            self.message = 'The sign-in code expired. Begin sign-in again.'
            return
        if now < self.next_poll:
            return
        self.next_poll = now + self.interval
        try:
            result = self.cloud.poll(self.enrollment['device_code'])
        except (ValueError, KeyError, httpx.HTTPError):
            self.message = 'Waiting for the dashboard connection. Retrying.'
            return
        error = result.get('error')
        if error == 'slow_down':
            self.interval += 5
            self.next_poll = now + self.interval
        elif error in ('access_denied', 'expired_token'):
            self.enrollment = None
            self.message = 'Sign-in ended. Begin sign-in again.'
        elif not error:
            self.spool.configure(dict(self.printer.private_config(), origin=self.cloud.origin,
                                      installation_id=self.installation_id, token=result['access_token']))
            self.completed_at = time.monotonic()

    def close(self):
        if self.cloud:
            self.cloud.close()

    def select_destination(self, destination):
        if destination not in ('choose', 'hosted', 'self-hosted'):
            raise ValueError('Choose where to connect Airkeep.')
        self.close()
        self.cloud = self.printer = None
        self.destination = None if destination == 'choose' else destination
        self.message = ''

    def printer_form(self, *, alternate=False):
        address = '''<label>Server address
                <input name="origin" type="url" placeholder="https://airkeep.example.com" required
                       autocomplete="off" autocapitalize="none" spellcheck="false">
            </label>''' if alternate else ''
        return f'''<p>Enable LAN access on your P2S and enter these details from its settings.</p>
        <form method="post" action="/printer" class="printer-form">
            {address}
            <label>Printer LAN IP <input name="printer_ip" required autocomplete="off" placeholder="192.168.1.42"></label>
            <label>Printer serial <input name="printer_serial" required autocomplete="off" spellcheck="false"></label>
            <label>LAN access code <input name="printer_code" type="password" required autocomplete="off"></label>
            <button class="primary">Test printer connection</button>
        </form>'''

    def page(self):
        back = '''<form method="post" action="/destination">
            <button class="back" name="destination" value="choose">Connection options</button>
        </form>'''
        if self.completed_at is not None:
            content = '''<h1>Setup complete</h1>
            <p>Airkeep is collecting readings and sending them to your dashboard. You can close this window.</p>'''
        elif self.enrollment:
            uri = html.escape(self.enrollment['verification_uri'], quote=True)
            code = html.escape(self.enrollment['user_code'])
            content = f'''<h1>Pair your relay</h1>
            <p>Open your dashboard, sign in, and enter this code to approve the relay.</p>
            <p class="pairing-code"><strong>{code}</strong></p>
            <a class="primary" href="{uri}" target="_blank" rel="noreferrer">Open Airkeep dashboard</a>
            <p>Keep this page open while Airkeep checks for approval.</p>'''
        elif self.printer:
            content = f'''{back}<h1>Printer connected</h1>
            <p>Airkeep verified your printer’s connection and LAN access code. Sign in to pair the relay with your account.</p>
            <form method="post" action="/enroll"><button class="primary">Begin dashboard sign-in</button></form>'''
        elif self.destination == 'hosted':
            content = f'''{back}<h1>Use Airkeep Hosted</h1>
            <p>Send readings to your account at <strong>dashboard.airkeep.io</strong>.</p>
            {self.printer_form()}'''
        elif self.destination == 'self-hosted':
            expanded = ' open' if self.message else ''
            content = f'''{back}<h1>Connect to my own server</h1>
            <p>For a self-hosted Docker setup, enter your printer settings on the server. The server connects to your printer over the local network.</p>
            <a class="primary" href="{DOCKER_GUIDE}" target="_blank" rel="noreferrer">Open Docker setup guide</a>
            <details{expanded}>
                <summary>Pair to a custom Airkeep Hosted deployment</summary>
                <p>Use this if your deployment supports relay pairing. Its HTTPS address is where this agent signs in and sends readings.</p>
                {self.printer_form(alternate=True)}
            </details>'''
        else:
            content = '''<h1>How do you want to connect?</h1>
            <form method="post" action="/destination" class="choices">
                <button name="destination" value="hosted">
                    <strong>Use Airkeep Hosted</strong>
                    <span>Send readings to your Airkeep account.</span>
                </button>
                <button name="destination" value="self-hosted">
                    <strong>Connect to my own server</strong>
                    <span>Set up a server you run yourself.</span>
                </button>
            </form>'''
        if self.message:
            content += '<p class="notice" role="status">' + html.escape(self.message) + '</p>'
        refresh = '<meta http-equiv="refresh" content="3">' if self.enrollment and self.completed_at is None else ''
        return f'''<!doctype html><html lang="en">
        <head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        {refresh}<title>Airkeep setup</title><style>{SETUP_STYLE}</style></head>
        <body><main><div class="wordmark">Airkeep</div>{content}</main></body></html>'''.encode()

    def handler(self):
        setup = self

        class Handler(BaseHTTPRequestHandler):
            def setup(self):
                super().setup()
                self.connection.settimeout(5)

            def log_message(self, *args):
                # Keep form values and enrollment codes out of logs.
                pass

            def valid_host(self):
                return self.headers.get('Host') == setup.origin.removeprefix('http://')

            def respond(self, status=200, content=b''):
                self.send_response(status)
                self.send_header('Content-Type', 'text/html; charset=utf-8')
                self.send_header('Content-Length', str(len(content)))
                self.send_header('Cache-Control', 'no-store')
                # Browsers need to send the real Origin on local form posts.
                self.send_header('Referrer-Policy', 'same-origin')
                self.send_header('X-Content-Type-Options', 'nosniff')
                self.send_header('Content-Security-Policy', "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'")
                if status == 303:
                    self.send_header('Location', '/')
                self.end_headers()
                self.wfile.write(content)

            def do_GET(self):
                if not self.valid_host() or self.path != '/':
                    self.respond(403)
                    return
                self.respond(content=setup.page())

            def do_POST(self):
                if (not self.valid_host() or self.headers.get('Origin') != setup.origin
                        or setup.completed_at is not None):
                    self.respond(403)
                    return
                try:
                    length = int(self.headers.get('Content-Length', '0'))
                    if (not 0 <= length <= 4096 or (length == 0 and self.path != '/enroll')
                            or self.headers.get('Content-Type') != 'application/x-www-form-urlencoded'):
                        self.respond(400)
                        return
                    fields = {key: value[0] for key, value in parse_qs(self.rfile.read(length).decode(), max_num_fields=8).items() if len(value) == 1}
                except (ValueError, UnicodeError):
                    self.respond(400)
                    return
                try:
                    if self.path == '/destination' and setup.enrollment is None:
                        setup.select_destination(fields.get('destination'))
                    elif self.path == '/printer' and setup.destination and not setup.printer and setup.enrollment is None:
                        origin = DEFAULT_ORIGIN if setup.destination == 'hosted' else https_origin(fields['origin'].strip())
                        printer = PrinterSettings.validate(fields)
                        if not setup.printer_test(printer):
                            setup.message = 'Printer test failed. Check LAN reachability, serial, access code and LAN mode, then try again.'
                        else:
                            setup.cloud = setup.cloud_factory(origin)
                            setup.printer = printer
                            setup.message = ''
                    elif self.path == '/enroll' and setup.printer and setup.enrollment is None:
                        setup.enrollment = setup.cloud.begin(setup.installation_id)
                        setup.interval = float(setup.enrollment.get('interval', 5))
                        setup.next_poll = time.monotonic() + setup.interval
                        setup.expires_at = time.monotonic() + float(setup.enrollment['expires_in'])
                        setup.message = ''
                    else:
                        self.respond(404)
                        return
                except (ValueError, KeyError, httpx.HTTPError):
                    setup.message = 'Setup could not complete. Check the settings and dashboard connection, then try again.'
                # The enrollment page refreshes automatically, so serve it at GET /.
                self.respond(303)

        return Handler


def run_setup(spool, port, stopped=None):
    setup = Setup(spool, port)
    try:
        with HTTPServer(('127.0.0.1', port), setup.handler()) as server:
            server.timeout = 0.5
            print(f'Open {setup.origin} to set up your printer.', flush=True)
            while setup.completed_at is None or time.monotonic() - setup.completed_at < 4:
                if stopped is not None and stopped.is_set():
                    raise SystemExit('Local setup stopped.')
                server.handle_request()
                setup.tick()
    finally:
        setup.close()
