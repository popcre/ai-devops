// Chrome account-lockout guard: a Node preload (NODE_OPTIONS=--require <this file>).
//
// Chrome started with a fresh profile checks whether the Windows password is blank
// by attempting a sign-in with an empty one. Windows logs event 4625 and counts it
// toward account lockout, so about ten automated launches lock the account.
// Before Node starts chrome.exe/chromium.exe with a new --user-data-dir, this writes
// the answer Chrome caches after that check, so Chrome skips it.
//
// Installed by bin/ai-chrome-lockout-guard.ps1. Every Node process on the computer
// loads this file: it must never throw and never change what a caller gets back.
// Owner, limits and retirement: docs/chrome-lockout-guard.md (popcre/ai-devops#3839).
'use strict';
try {
  const cp = require('child_process'), fs = require('fs'), path = require('path');
  const { promisify } = require('util');

  // Real Chrome's own recorded answer when it has one; otherwise "not blank".
  const passwordIsBlank = () => {
    try {
      const file = path.join(process.env.LOCALAPPDATA, 'Google', 'Chrome', 'User Data', 'Local State');
      return JSON.parse(fs.readFileSync(file, 'utf8')).password_manager.os_password_blank === true;
    } catch (_) { return false; }
  };

  const seed = (cmd, args) => {
    try {
      if (typeof cmd !== 'string' || !/(^|[\\/"])chrom(e|ium)\.exe"?$/i.test(cmd) || !Array.isArray(args)) return;
      const flag = args.find((a) => typeof a === 'string' && a.startsWith('--user-data-dir='));
      if (!flag) return;
      const dir = flag.slice('--user-data-dir='.length).replace(/^"|"$/g, '');
      if (!path.isAbsolute(dir)) return;
      // Chrome creates a missing profile folder itself, and then runs the check.
      fs.mkdirSync(dir, { recursive: true });
      // Chrome rechecks only when the password changed after this time (its clock:
      // microseconds since 1601, stored as a string), so "now" is always current.
      const now = String((BigInt(Date.now()) + 11644473600000n) * 1000n);
      // "wx": never touch a profile that already has its own Local State.
      fs.writeFileSync(path.join(dir, 'Local State'), JSON.stringify({ password_manager: {
        os_password_blank: passwordIsBlank(), os_password_last_changed: now } }), { flag: 'wx' });
    } catch (_) {}
  };

  for (const name of ['spawn', 'execFile']) {
    const original = cp[name];
    const wrapped = function (cmd, args, ...rest) {
      seed(cmd, args);
      return original.call(this, cmd, args, ...rest);
    };
    // Keep everything attached to the original. Without execFile's custom promisify,
    // util.promisify(execFile) resolves to a bare string instead of { stdout, stderr }.
    const props = Object.getOwnPropertyDescriptors(original);
    const custom = props[promisify.custom];
    if (custom) {
      const promised = custom.value;
      custom.value = function (cmd, args, ...rest) {
        seed(cmd, args);
        return promised.call(this, cmd, args, ...rest);
      };
    }
    Object.defineProperties(wrapped, props);
    cp[name] = wrapped;
  }
  // Makes `import { spawn } from 'child_process'` see the wrapped functions too.
  require('module').syncBuiltinESMExports();
} catch (_) {}
