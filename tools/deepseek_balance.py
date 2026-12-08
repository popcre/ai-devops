#!/usr/bin/env python3
"""One bounded, non-generating OpenRouter credit read; the key arrives on stdin.

DeepSeek runs only through OpenRouter (the direct DeepSeek account is retired,
owner ruling 2026-12-08), so its credit is the OpenRouter reviewer key's
remaining limit (GET /api/v1/key) and the account's remaining credits
(GET /api/v1/credits; skipped when the key may not read it). No balance figure
is printed: only available / exhausted / unknown and a reason.
"""
import datetime
import hashlib
import json
import math
import socket
import sys
import urllib.error
import urllib.request

KEY_ENDPOINT = 'https://openrouter.ai/api/v1/key'
CREDITS_ENDPOINT = 'https://openrouter.ai/api/v1/credits'
MAX_RESPONSE_BYTES = 65536


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def _number(value):
    return type(value) in (int, float) and math.isfinite(value)


def _read(open_request, url, key):
    request = urllib.request.Request(url, headers={'Authorization': 'Bearer ' + key}, method='GET')
    with open_request(request, timeout=5) as response:
        payload = response.read(MAX_RESPONSE_BYTES + 1)
    if len(payload) > MAX_RESPONSE_BYTES:
        raise ValueError('oversize')
    data = json.loads(payload)
    if not isinstance(data, dict) or not isinstance(data.get('data'), dict):
        raise ValueError('malformed')
    return data['data']


def observation(key, *, opener=None, now=None):
    checked = (now or datetime.datetime.now(datetime.timezone.utc)).strftime('%Y-%m-%dT%H:%M:%SZ')
    result = {'schema_version': 1, 'provider': 'deepseek', 'state': 'unknown',
              'checked_at': checked, 'provider_version': 'openrouter-api-v1',
              'qualified_version': 'openrouter-key-credits-v1',
              'source_kind': 'official-openrouter-key-credits',
              'credential_profile_scope': None, 'model_scope': 'deepseek-flash',
              'reason': 'authentication-error', 'reset_at': None}
    if not isinstance(key, str) or not key or any(ord(c) < 33 or ord(c) > 126 for c in key):
        return result
    result['credential_profile_scope'] = 'sha256:' + hashlib.sha256(key.encode()).hexdigest()
    open_request = opener or urllib.request.build_opener(NoRedirect()).open
    try:
        try:
            info = _read(open_request, KEY_ENDPOINT, key)
        except urllib.error.HTTPError as error:
            if error.code == 402:  # OpenRouter: credit limit exceeded
                result.update(state='exhausted', reason='reported-exhaustion')
                return result
            raise
        remaining = info.get('limit_remaining')
        if remaining is not None and not _number(remaining):
            result['reason'] = 'malformed-response'
            return result
        exhausted = remaining is not None and remaining <= 0
        if exhausted:
            resets = (info.get('effective_budget') or {}).get('resets_at')
            result['reset_at'] = resets if isinstance(resets, str) else None
        else:
            try:
                credits = _read(open_request, CREDITS_ENDPOINT, key)
            except urllib.error.HTTPError as error:
                if error.code not in (401, 403):  # a key that may not read account credits
                    raise
                credits = None
            if credits is not None:
                total, used = credits.get('total_credits'), credits.get('total_usage')
                if not (_number(total) and _number(used)):
                    result['reason'] = 'malformed-response'
                    return result
                exhausted = total - used <= 0
        result.update(state='exhausted' if exhausted else 'available',
                      reason='reported-exhaustion' if exhausted else 'reported-capacity')
    except urllib.error.HTTPError as error:
        result['reason'] = 'authentication-error' if error.code in (401, 403) else 'transport-error'
    except (TimeoutError, socket.timeout):
        result['reason'] = 'timeout'
    except (json.JSONDecodeError, UnicodeDecodeError):
        result['reason'] = 'malformed-response'
    except urllib.error.URLError as error:
        result['reason'] = 'timeout' if isinstance(error.reason, (TimeoutError, socket.timeout)) else 'transport-error'
    except ValueError:
        result['reason'] = 'malformed-response'
    except OSError:
        result['reason'] = 'transport-error'
    return result


def main():
    key = sys.stdin.read(4097)
    if len(key) > 4096:
        key = ''
    print(json.dumps(observation(key.rstrip('\r\n')), separators=(',', ':')))
    return 0


if __name__ == '__main__':
    sys.exit(main())
