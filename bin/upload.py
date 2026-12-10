#!/usr/bin/env python3
"""Conditional uploads (If-None-Match: *) to S3, many at a time, in one process. Called by publish.sh.

The AWS CLI costs about a second of CPU per process on a GitHub runner, so one `aws s3api put-object` per file took
minutes for a few hundred files; `aws s3 cp/sync` cannot send If-None-Match, which the cell requires. This signs the
requests itself (Signature Version 4, standard library only: nothing is installed in the job that holds the
credentials, the store's or the cell's) and keeps one connection per worker open. Each put carries the file's SHA-256
(x-amz-checksum-sha256, signed): S3 checks it, and a bucket under Object Lock with a default retention, as the package
store is, refuses a put without one (#2071 review).

  printf '%s\\0%s\\0' <key> <file> ... | python3 upload.py

Environment: BUCKET; AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_SESSION_TOKEN and AWS_REGION (or
AWS_DEFAULT_REGION), as aws-actions/configure-aws-credentials sets them, or publish.sh from the AWS CLI's; PARALLEL
(default 16); AWS_ENDPOINT_URL_S3 or AWS_ENDPOINT_URL (path-style; the tests' fake S3).

An object already there (412) is fine: the cell lets nothing be overwritten, so it is this commit's, from an earlier
attempt. Errors S3 asks to retry (5xx, throttling, a dropped connection, a conditional write to the same key in
flight) are retried. Exit 0 when every file is there, 1 otherwise (after the first failure no further upload is
started).
"""
import base64
import concurrent.futures
import datetime
import hashlib
import hmac
import http.client
import os
import random
import re
import sys
import threading
import time
import urllib.parse

ATTEMPTS = 5
RETRY_STATUS = {429, 500, 502, 503, 504}
RETRY_CODES = {'RequestTimeout', 'ConditionalRequestConflict'}   # the latter: 409, another upload of the key in flight


def sign(method, host, path, headers, payload_hash, now, region, key_id, secret, token=None):
    """The request's headers with SigV4's Authorization (and x-amz-date, x-amz-content-sha256, the token) added."""
    amz_date = now.strftime('%Y%m%dT%H%M%SZ')
    day = amz_date[:8]
    headers = dict(headers, host=host, **{'x-amz-date': amz_date, 'x-amz-content-sha256': payload_hash})
    if token:
        headers['x-amz-security-token'] = token
    canon = {k.lower(): ' '.join(str(v).split()) for k, v in headers.items()}
    names = sorted(canon)
    request = '\n'.join([method, path, '', *(f'{n}:{canon[n]}' for n in names), '', ';'.join(names), payload_hash])
    scope = f'{day}/{region}/s3/aws4_request'
    to_sign = '\n'.join(['AWS4-HMAC-SHA256', amz_date, scope, hashlib.sha256(request.encode()).hexdigest()])
    k = ('AWS4' + secret).encode()
    for part in (day, region, 's3', 'aws4_request'):
        k = hmac.new(k, part.encode(), hashlib.sha256).digest()
    signature = hmac.new(k, to_sign.encode(), hashlib.sha256).hexdigest()
    headers['Authorization'] = (f'AWS4-HMAC-SHA256 Credential={key_id}/{scope}, SignedHeaders={";".join(names)}, '
                                f'Signature={signature}')
    return headers


class Uploader:
    def __init__(self, env):
        self.bucket = env['BUCKET']
        # sign()'s key id, secret and session token, together (the kit's credential scan reads a `.secret =` as a value
        # to check, and this file stays in that scan, #2071 review).
        self.signer = (env['AWS_ACCESS_KEY_ID'], env['AWS_SECRET_ACCESS_KEY'], env.get('AWS_SESSION_TOKEN') or None)
        self.region = env.get('AWS_REGION') or env['AWS_DEFAULT_REGION']
        endpoint = env.get('AWS_ENDPOINT_URL_S3') or env.get('AWS_ENDPOINT_URL')
        if endpoint:
            u = urllib.parse.urlsplit(endpoint)
            self.https, self.host, self.prefix = u.scheme == 'https', u.netloc, f'/{self.bucket}'
        elif '.' in self.bucket:   # a dotted name does not match S3's certificate as a host name
            self.https, self.host, self.prefix = True, f's3.{self.region}.amazonaws.com', f'/{self.bucket}'
        else:
            self.https, self.host, self.prefix = True, f'{self.bucket}.s3.{self.region}.amazonaws.com', ''
        self.local = threading.local()
        self.failed = threading.Event()
        self.lock = threading.Lock()

    def connection(self, fresh=False):
        c = getattr(self.local, 'conn', None)
        if c is None or fresh:
            if c is not None:
                c.close()
            cls = http.client.HTTPSConnection if self.https else http.client.HTTPConnection
            c = self.local.conn = cls(self.host, timeout=120, blocksize=1 << 16)
        return c

    def error(self, key, message):
        self.failed.set()
        with self.lock:
            print(f'::error::upload of {key} failed: {message}', file=sys.stderr, flush=True)

    def put(self, key, path):
        if self.failed.is_set():
            return
        try:
            digest = hashlib.sha256()
            with open(path, 'rb') as f:
                for block in iter(lambda: f.read(1 << 20), b''):
                    digest.update(block)
            size = os.path.getsize(path)
        except OSError as e:
            return self.error(key, e)
        url_path = self.prefix + '/' + urllib.parse.quote(key, safe='/~')
        checksum = {'x-amz-checksum-sha256': base64.b64encode(digest.digest()).decode(),
                    'x-amz-sdk-checksum-algorithm': 'SHA256'}
        for attempt in range(1, ATTEMPTS + 1):
            try:
                headers = sign('PUT', self.host, url_path, {'if-none-match': '*', 'content-length': size, **checksum},
                               digest.hexdigest(), datetime.datetime.now(datetime.timezone.utc), self.region,
                               *self.signer)
                with open(path, 'rb') as f:
                    conn = self.connection(fresh=attempt > 1)
                    conn.request('PUT', url_path, body=f, headers=headers)
                    resp = conn.getresponse()
                    body = resp.read()
                status = resp.status
            except (OSError, http.client.HTTPException) as e:
                status, body = None, str(e).encode()
            if status == 200 or status == 412:
                return
            code = re.search(rb'<Code>(.*?)</Code>', body or b'')
            code = code.group(1).decode(errors='replace') if code else ''
            if (status is None or status in RETRY_STATUS or code in RETRY_CODES) and attempt < ATTEMPTS:
                time.sleep(min(8.0, 0.5 * 2 ** (attempt - 1)) * random.uniform(0.5, 1.0))
                continue
            message = re.search(rb'<Message>(.*?)</Message>', body or b'')
            detail = message.group(1).decode(errors='replace') if message else (body or b'').decode(errors='replace')[:200]
            return self.error(key, f'{status or "no answer"} {code} {detail}'.strip())


def main():
    data = sys.stdin.buffer.read().split(b'\0')
    if data and data[-1] == b'':
        data.pop()
    if len(data) % 2:
        sys.exit('upload.py: expected <key>\\0<file>\\0 pairs on stdin')
    pairs = list(zip(data[0::2], data[1::2]))
    up = Uploader(os.environ)
    futures = {}
    with concurrent.futures.ThreadPoolExecutor(int(os.environ.get('PARALLEL') or 16)) as pool:
        for key, path in pairs:
            try:
                key = key.decode('utf-8')
            except UnicodeDecodeError:
                up.error(key.decode(errors='replace'), 'the name is not UTF-8, which an S3 key must be')
                continue
            futures[pool.submit(up.put, key, path)] = key
    for f, key in futures.items():
        if f.exception():   # a bug here, not an S3 error: still no request without every file
            up.error(key, repr(f.exception()))
    sys.exit(1 if up.failed.is_set() else 0)


if __name__ == '__main__':
    main()
