import json
import logging
import socket
import subprocess
import sys
import threading
import time
import urllib.request
import boto3
from botocore.config import Config
from datetime import datetime, timedelta, timezone
from email.utils import format_datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

CONFIG = json.loads(Path('/etc/red-aula/config.json').read_text(encoding='utf-8'))
HTML = Path('/opt/red-aula/index.html').read_bytes()
FAULT = Path('/var/lib/red-aula/fault.json')
IMDS = 'http://169.254.169.254/latest'
LOG = logging.getLogger('red-aula-u3')
logging.basicConfig(level=logging.INFO, format='%(asctime)s %(levelname)s %(message)s')
LOAD_LOCK = threading.Lock()
LOAD_PROCESS = None
LOAD_UNTIL = None
LOAD_SECONDS = 300
ACTION_COOKIE = 'RED_AULA_U3_ACTION'
ACTION_COOKIE_CLEAR = (ACTION_COOKIE +
                       '=; Max-Age=0; Expires=Thu, 01 Jan 1970 00:00:00 GMT; Path=/; HttpOnly; SameSite=Lax')
GROUP_LOCK = threading.Lock()
GROUP_CACHE = (0.0, None)
AWS_CONFIG = Config(connect_timeout=2, read_timeout=3, retries={'max_attempts': 1})
ELB = boto3.client('elbv2', region_name=CONFIG['aws_region'], config=AWS_CONFIG)
ASG = boto3.client('autoscaling', region_name=CONFIG['aws_region'], config=AWS_CONFIG)
CPU_WORKER = '''import hashlib, sys, time
end = time.monotonic() + int(sys.argv[1])
value = b'Red Aula U3'
while time.monotonic() < end:
    value = hashlib.sha256(value).digest()
'''

if not isinstance(CONFIG.get('portal_version'), str) or not CONFIG['portal_version']:
    raise ValueError('portal_version faltante')
if not isinstance(CONFIG.get('build_ref'), str) or not CONFIG['build_ref']:
    raise ValueError('build_ref faltante')
for key in ('aws_region', 'asg_name', 'target_group_arn'):
    if not isinstance(CONFIG.get(key), str) or not CONFIG[key]:
        raise ValueError(key + ' faltante')

def utc_now():
    return datetime.now(timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z')

def identity():
    request = urllib.request.Request(IMDS + '/api/token', method='PUT',
        headers={'X-aws-ec2-metadata-token-ttl-seconds': '60'})
    with urllib.request.urlopen(request, timeout=2) as response:
        token = response.read().decode('utf-8')
    result = {}
    for key, endpoint in (
        ('instance_id', 'instance-id'),
        ('private_ip', 'local-ipv4'),
        ('availability_zone', 'placement/availability-zone'),
    ):
        request = urllib.request.Request(IMDS + '/meta-data/' + endpoint,
            headers={'X-aws-ec2-metadata-token': token})
        with urllib.request.urlopen(request, timeout=2) as response:
            result[key] = response.read().decode('utf-8')
    if not all(result.values()):
        raise RuntimeError('IMDSv2 devolvio identidad incompleta')
    return result

IDENTITY = identity()


def group_status(force=False):
    global GROUP_CACHE
    with GROUP_LOCK:
        if not force and GROUP_CACHE[1] is not None and time.monotonic() - GROUP_CACHE[0] < 10:
            return GROUP_CACHE[1]
        try:
            groups = ASG.describe_auto_scaling_groups(
                AutoScalingGroupNames=[CONFIG['asg_name']])['AutoScalingGroups']
            if len(groups) != 1:
                raise RuntimeError('ASG no encontrado')
            group = groups[0]
            raw_targets = ELB.describe_target_health(
                TargetGroupArn=CONFIG['target_group_arn'])['TargetHealthDescriptions']
            members = [
                {'instance_id': item['InstanceId'],
                 'lifecycle': item['LifecycleState'],
                 'health': item['HealthStatus']}
                for item in group['Instances']
            ]
            targets = [
                {'instance_id': item['Target']['Id'],
                 'state': item['TargetHealth']['State'],
                 'reason': item['TargetHealth'].get('Reason')}
                for item in raw_targets
            ]
            healthy_members = {m['instance_id'] for m in members
                               if m['lifecycle'] == 'InService' and m['health'] == 'Healthy'}
            healthy_targets = {t['instance_id'] for t in targets if t['state'] == 'healthy'}
            active = healthy_members & healthy_targets
            result = {
                'available': True, 'observed_at_utc': utc_now(),
                'asg_name': CONFIG['asg_name'],
                'desired_capacity': group['DesiredCapacity'],
                'members': members, 'targets': targets,
                'healthy_count': len(active),
                'ready_for_fault': group['DesiredCapacity'] >= 2 and
                                   len(active) >= 2 and IDENTITY['instance_id'] in active,
            }
        except Exception as exc:
            LOG.warning('No se pudo consultar el estado del grupo: %s', exc)
            result = {'available': False, 'observed_at_utc': utc_now(),
                      'ready_for_fault': False,
                      'error': 'Consulta del grupo no disponible; revise IAM, red y logs'}
        GROUP_CACHE = (time.monotonic(), result)
        return result

def load_status():
    with LOAD_LOCK:
        active = LOAD_PROCESS is not None and LOAD_PROCESS.poll() is None
        return active, LOAD_UNTIL if active else None

def status():
    load_active, load_until = load_status()
    return {
        'project': 'Red Aula', 'phase': 'U3', 'provider': 'AWS',
        'version': CONFIG['portal_version'], 'build_ref': CONFIG['build_ref'],
        'health': 'failed' if FAULT.exists() else 'ok',
        'cpu_load_active': load_active, 'cpu_load_until_utc': load_until,
        'hostname': socket.gethostname(), 'observed_at_utc': utc_now(),
        **IDENTITY,
    }

class Handler(BaseHTTPRequestHandler):
    server_version = 'RedAulaU3'

    def reply(self, code, body, content_type='application/json', headers=None):
        raw = body if isinstance(body, bytes) else json.dumps(body, ensure_ascii=False).encode('utf-8')
        self.send_response(code)
        self.send_header('Content-Type', content_type + '; charset=utf-8')
        self.send_header('Content-Length', str(len(raw)))
        self.send_header('Cache-Control', 'no-store')
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('Referrer-Policy', 'no-referrer')
        self.send_header('Content-Security-Policy', "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'")
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self):
        route = urlsplit(self.path).path
        if route == '/':
            self.reply(200, HTML, 'text/html')
        elif route == '/health':
            self.reply(503 if FAULT.exists() else 200,
                {'health': 'failed' if FAULT.exists() else 'ok',
                 'instance_id': IDENTITY['instance_id'], 'observed_at_utc': utc_now()})
        elif route == '/api/status':
            self.reply(200, status())
        elif route == '/api/group':
            group = group_status()
            self.reply(200 if group['available'] else 503, group)
        elif route == '/api/check':
            self.reply(503 if FAULT.exists() else 200,
                {'functional_check': 'failed' if FAULT.exists() else 'ok', **status()})
        else:
            self.reply(404, {'error': 'Ruta no encontrada'})

    def do_POST(self):
        route = urlsplit(self.path).path
        if route == '/api/release-action':
            self.reply(200, {'released': True},
                       headers={'Set-Cookie': ACTION_COOKIE_CLEAR})
            return
        if route in ('/api/prepare-fault', '/api/prepare-load'):
            if FAULT.exists() or load_status()[0]:
                self.reply(409, {'error': 'Espere a que termine la falla o la carga local'})
                return
            if route == '/api/prepare-fault':
                group = group_status(force=True)
                if not group['ready_for_fault']:
                    self.reply(409, {'error': 'Se requieren dos miembros y destinos saludables',
                                     'group': group})
                    return
            self.reply(200, {'instance_id': IDENTITY['instance_id'], 'status': status()},
                       headers={'Set-Cookie': ACTION_COOKIE + '=' + IDENTITY['instance_id'] +
                                '; Max-Age=120; Expires=' +
                                format_datetime(datetime.now(timezone.utc) + timedelta(seconds=120), usegmt=True) +
                                '; Path=/; HttpOnly; SameSite=Lax'})
            return
        if route not in ('/api/fault', '/api/load'):
            self.reply(404, {'error': 'Ruta no encontrada'})
            return
        try:
            size = int(self.headers.get('Content-Length', '0'))
            if not 0 < size <= 1024:
                self.reply(400, {'error': 'Solicitud invalida'})
                return
            body = json.loads(self.rfile.read(size))
        except (ValueError, TypeError, json.JSONDecodeError):
            self.reply(400, {'error': 'JSON invalido'})
            return
        if not isinstance(body, dict):
            self.reply(400, {'error': 'Se esperaba un objeto JSON'})
            return
        instance_id = IDENTITY['instance_id']
        action = 'CARGA ' if route == '/api/load' else 'FALLA '
        if (body.get('expected_instance') != instance_id or
                body.get('confirmation') != action + instance_id):
            self.reply(409, {'error': 'La solicitud llego a otra instancia o falta confirmacion',
                             'actual_instance': instance_id})
            return
        if body.get('confirmed') is not True:
            self.reply(400, {'error': 'Falta confirmacion de las comprobaciones previas'})
            return
        if FAULT.exists():
            self.reply(409, {'error': 'Falla ya activa', 'instance_id': instance_id})
            return
        if route == '/api/load':
            global LOAD_PROCESS, LOAD_UNTIL
            with LOAD_LOCK:
                if LOAD_PROCESS is not None and LOAD_PROCESS.poll() is None:
                    self.reply(409, {'error': 'Carga ya activa en esta instancia',
                                     'instance_id': instance_id})
                    return
                LOAD_PROCESS = subprocess.Popen(
                    [sys.executable, '-B', '-c', CPU_WORKER, str(LOAD_SECONDS)],
                    stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL)
                LOAD_UNTIL = (datetime.now(timezone.utc) +
                              timedelta(seconds=LOAD_SECONDS)).isoformat(timespec='seconds').replace('+00:00', 'Z')
            LOG.info('Carga CPU iniciada instance=%s seconds=%s pid=%s',
                     instance_id, LOAD_SECONDS, LOAD_PROCESS.pid)
            self.reply(202, {'event': 'local_cpu_load', 'instance_id': instance_id,
                             'duration_seconds': LOAD_SECONDS, 'cpu_workers': 1,
                             'until_utc': LOAD_UNTIL},
                       headers={'Set-Cookie': ACTION_COOKIE_CLEAR})
            return
        if load_status()[0]:
            self.reply(409, {'error': 'Espere a que termine la carga CPU antes de iniciar la falla'})
            return
        group = group_status(force=True)
        if not group['ready_for_fault']:
            self.reply(409, {'error': 'Se requieren dos miembros y destinos saludables; no se inicio la falla',
                             'group': group})
            return
        event = {'event': 'local_health_failure', 'instance_id': instance_id,
                 'started_at_utc': utc_now()}
        FAULT.write_text(json.dumps(event), encoding='utf-8')
        LOG.warning('Falla local activada instance=%s', instance_id)
        self.reply(202, {'message': 'Falla local activada; observar Target Group y ASG', **event},
                   headers={'Set-Cookie': ACTION_COOKIE_CLEAR})

    def log_message(self, fmt, *args):
        LOG.info('%s %s', self.client_address[0], fmt % args)

ThreadingHTTPServer(('0.0.0.0', 80), Handler).serve_forever()
