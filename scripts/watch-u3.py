#!/usr/bin/env python3
"""Registra HTTP y capacidad AWS del ejemplo Red Aula U3 en dos CSV."""
import argparse
import csv
import json
import subprocess
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

def utc():
    return datetime.now(timezone.utc).isoformat(timespec='seconds').replace('+00:00', 'Z')

def aws_json(*args):
    command = ['aws', *args, '--region', 'us-east-1', '--output', 'json', '--no-cli-pager']
    result = subprocess.run(command, capture_output=True, text=True, timeout=20)
    if result.returncode:
        raise RuntimeError(result.stderr.strip()[:300])
    return json.loads(result.stdout)

def http_sample(url):
    try:
        with urllib.request.urlopen(url.rstrip('/') + '/api/check', timeout=8) as response:
            code = response.status
            body = response.read(8192)
    except urllib.error.HTTPError as error:
        code = error.code
        body = error.read(8192)
    except Exception as error:
        return [utc(), '', '', '', '', '', type(error).__name__ + ': ' + str(error)[:180]]
    try:
        value = json.loads(body)
    except (ValueError, UnicodeDecodeError):
        value = {}
    if not isinstance(value, dict):
        value = {}
    return [utc(), code, value.get('instance_id', ''), value.get('availability_zone', ''),
            value.get('functional_check', ''), value.get('cpu_load_active', ''), '']

def capacity_sample(asg_name, target_group_arn):
    stamp = utc()
    try:
        groups = aws_json('autoscaling', 'describe-auto-scaling-groups',
                          '--auto-scaling-group-names', asg_name)['AutoScalingGroups']
        if len(groups) != 1:
            raise RuntimeError('ASG no encontrado')
        group = groups[0]
        targets = aws_json('elbv2', 'describe-target-health',
                           '--target-group-arn', target_group_arn)['TargetHealthDescriptions']
        members = group['Instances']
        ready = [x for x in members if x['LifecycleState'] == 'InService' and x['HealthStatus'] == 'Healthy']
        healthy = [x for x in targets if x['TargetHealth']['State'] == 'healthy']
        return [stamp, group['DesiredCapacity'], len(members), len(ready), len(healthy),
                ' '.join(x['InstanceId'] for x in members),
                ' '.join(x['Target']['Id'] for x in healthy), '']
    except Exception as error:
        return [stamp, '', '', '', '', '', '', type(error).__name__ + ': ' + str(error)[:180]]

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--url', required=True)
    parser.add_argument('--asg', default='lab-red-aula-u3-asg')
    parser.add_argument('--target-group-arn', required=True)
    parser.add_argument('--seconds', type=int, default=900)
    parser.add_argument('--http-period', type=int, default=5)
    parser.add_argument('--capacity-period', type=int, default=15)
    parser.add_argument('--out', default='evidencias/aws')
    args = parser.parse_args()
    if args.seconds < 30 or args.http_period < 2 or args.capacity_period < 5:
        parser.error('Duracion o cadencia demasiado corta')

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    suffix = datetime.now(timezone.utc).strftime('%Y%m%d-%H%M%S')
    portal_path = out / f'u3-portal-{suffix}.csv'
    capacity_path = out / f'u3-capacity-{suffix}.csv'
    print('Portal:', portal_path, flush=True)
    print('Capacidad:', capacity_path, flush=True)
    deadline = time.monotonic() + args.seconds
    next_capacity = 0.0

    with portal_path.open('w', newline='', encoding='utf-8') as pf, \
         capacity_path.open('w', newline='', encoding='utf-8') as cf:
        portal = csv.writer(pf)
        capacity = csv.writer(cf)
        portal.writerow(['utc', 'http_code', 'instance_id', 'availability_zone', 'functional_check', 'cpu_load_active', 'error'])
        capacity.writerow(['utc', 'desired', 'members', 'asg_healthy', 'targets_healthy', 'instance_ids', 'healthy_target_ids', 'error'])
        try:
            while time.monotonic() < deadline:
                started = time.monotonic()
                portal.writerow(http_sample(args.url))
                pf.flush()
                if started >= next_capacity:
                    capacity.writerow(capacity_sample(args.asg, args.target_group_arn))
                    cf.flush()
                    next_capacity = started + args.capacity_period
                time.sleep(max(0, min(args.http_period - (time.monotonic() - started), deadline - time.monotonic())))
        except KeyboardInterrupt:
            print('Observacion detenida por el operador.', flush=True)
    print('Registros guardados.', flush=True)

if __name__ == '__main__':
    main()
