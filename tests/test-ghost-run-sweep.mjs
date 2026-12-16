// Guard: the ghost-run sweeper's decision logic (2026-11-11 20:22Z batch;
// popcre/ai-devops#2367; ported from popcre/shared-db#6215/#6216). Everything
// here is offline: the pure planning function runs against fixture queued-run
// listings, and the live sweep runs against a fake transport, proving the
// exact decisions the live pass makes:
//
//   - a ghost is a run the listing shows as queued past the age floor with
//     no job ever created,
//   - young queued runs and progressing runs are left alone,
//   - a surviving ghost (delete refused) is reported, never swallowed,
//   - dry-run touches nothing.
//
// Run: node --test tests/test-ghost-run-sweep.mjs
import test from 'node:test'
import assert from 'node:assert/strict'
import {
  planGhostActions,
  runGhostSweep,
  DEFAULT_GHOST_MIN_AGE_MS,
  DEFAULT_LISTING_RETRY_DELAY_MS,
  DEFAULT_LISTING_RETRY_BUDGET_MS,
} from '../tools/ci/ghost-run-sweep.mjs'

const GHOST_NOW = Date.parse('2026-11-12T22:00:00Z')
const ghost = (over) => ({ id: 9001, status: 'queued', created_at: '2026-11-11T20:22:36Z', name: 'verify', head_branch: 'fix/some-pr', ...over })

test('planGhostActions reaps only old queued runs with no jobs', () => {
  const { reap, notes } = planGhostActions([
    ghost({ jobsCount: 0, recordMissing: true }),
    ghost({ id: 9002, created_at: '2026-11-12T21:50:00Z' }), // 10m old: grace
    ghost({ id: 9003, status: 'in_progress' }), // progressing: never touched
    ghost({ id: 9004, jobsCount: 1 }), // created a job: not a ghost
    ghost({ id: 'not-a-number' }), // unreadable entry: skipped, never guessed
  ], GHOST_NOW, DEFAULT_GHOST_MIN_AGE_MS)
  assert.deepEqual(reap.map((g) => g.id), [9001])
  assert.match(reap[0].reason, /ghost record/)
  assert.ok(notes.some((n) => n.id === 9002 && n.action === 'skip-young-run'))
  assert.ok(notes.some((n) => n.action === 'skip-unreadable-run'))
})

test('runGhostSweep cancels, deletes, and reports what survived', () => {
  const calls = []
  let listingPass = 0
  const io = {
    recordMissing: endpoint => !endpoint.endsWith("/9004"),
    readJson: (args) => {
      if (args[1].includes("/jobs?filter=all")) return { total_count: args[1].includes("/9003/") ? 1 : 0 }
      assert.match(String(args[1]), /status=queued/)
      listingPass += 1
      // Second pass: 9001 reaped, 9002 survived every mutation.
      return { workflow_runs: listingPass === 1 ? [ghost({}), ghost({ id: 9003 }), ghost({ id: 9004 }), ghost({ id: 9002, created_at: '2026-11-11T21:22:36Z' })] : [ghost({ id: 9002, created_at: '2026-11-11T21:22:36Z' })] }
    },
    cancelRun: (repo, id) => { calls.push(['cancel', repo, id]) },
    deleteRun: (repo, id) => {
      calls.push(['delete', repo, id])
      if (id === 9002) throw new Error('404 Not Found')
    },
    log: () => {},
  }
  const result = runGhostSweep({ repo: 'acme/widgets', io, nowMs: GHOST_NOW, minAgeMs: DEFAULT_GHOST_MIN_AGE_MS })
  assert.deepEqual(calls, [
    ['cancel', 'acme/widgets', 9001], ['delete', 'acme/widgets', 9001],
    ['cancel', 'acme/widgets', 9002], ['delete', 'acme/widgets', 9002],
  ])
  assert.equal(result.reap.length, 2)
  assert.deepEqual(result.remaining.map((g) => g.id), [9002], 'the surviving ghost must be reported, not swallowed')
})

test('runGhostSweep dry-run touches nothing', () => {
  const calls = []
  const io = {
    recordMissing: () => true,
    readJson: args => args[1].includes("/jobs?") ? { total_count: 0 } : { workflow_runs: [ghost({})] },
    cancelRun: (...a) => { calls.push(['cancel', ...a]) },
    deleteRun: (...a) => { calls.push(['delete', ...a]) },
    log: () => {},
  }
  const result = runGhostSweep({ repo: 'acme/widgets', io, nowMs: GHOST_NOW, minAgeMs: DEFAULT_GHOST_MIN_AGE_MS, dryRun: true })
  assert.deepEqual(calls, [])
  assert.equal(result.reap.length, 1)
  assert.deepEqual(result.remaining, [])
})

test('reads later pages during discovery and survivor verification', () => {
  const pages = []
  const writes = []
  const io = {
    readJson: ([, endpoint]) => {
      if (endpoint.includes('/jobs?')) return { total_count: 0 }
      const page = Number(new URLSearchParams(endpoint.split('?')[1]).get('page'))
      pages.push(page)
      const runs = page === 1
        ? Array.from({ length: 100 }, (_, i) => ghost({ id: i + 1 }))
        : [ghost({})]
      return { total_count: 101, workflow_runs: runs }
    },
    recordMissing: endpoint => endpoint.endsWith('/9001'),
    cancelRun: (_, id) => writes.push(id),
    deleteRun: (_, id) => writes.push(id),
    log: () => {},
  }
  const result = runGhostSweep({ repo: 'acme/widgets', nowMs: GHOST_NOW, io })
  assert.deepEqual(pages, [1, 2, 1, 2])
  assert.deepEqual(writes, [9001, 9001])
  assert.deepEqual(result.remaining.map(run => run.id), [9001])
})

test('runGhostSweep retries an incomplete discovery listing once and proceeds', () => {
  const sleeps = []
  const logs = []
  const mutations = []
  let listingCalls = 0
  const io = {
    readJson: args => {
      if (args[1].includes('/jobs?')) return { total_count: 0 }
      listingCalls += 1
      return { total_count: listingCalls === 1 ? 2 : 1, workflow_runs: [ghost({})] }
    },
    recordMissing: () => false,
    cancelRun: (...args) => mutations.push(['cancel', ...args]),
    deleteRun: (...args) => mutations.push(['delete', ...args]),
    sleep: ms => sleeps.push(ms),
    clock: () => 0,
    log: line => logs.push(line),
  }

  const result = runGhostSweep({ repo: 'acme/widgets', io, nowMs: GHOST_NOW })

  assert.equal(listingCalls, 2)
  assert.deepEqual(sleeps, [DEFAULT_LISTING_RETRY_DELAY_MS])
  assert.ok(logs.some(line => /incomplete queued run listing .*retrying/.test(line)))
  assert.deepEqual(result.reap, [])
  assert.deepEqual(mutations, [])
})

test('runGhostSweep fails closed when discovery remains incomplete after one retry', () => {
  const sleeps = []
  const mutations = []
  let listingCalls = 0
  const io = {
    readJson: () => {
      listingCalls += 1
      return { total_count: 2, workflow_runs: [ghost({})] }
    },
    recordMissing: () => true,
    cancelRun: (...args) => mutations.push(['cancel', ...args]),
    deleteRun: (...args) => mutations.push(['delete', ...args]),
    sleep: ms => sleeps.push(ms),
    clock: () => 0,
    log: () => {},
  }

  assert.throws(() => runGhostSweep({ repo: 'acme/widgets', io, nowMs: GHOST_NOW }), /incomplete queued run listing/)
  assert.equal(listingCalls, 2)
  assert.deepEqual(sleeps, [DEFAULT_LISTING_RETRY_DELAY_MS])
  assert.deepEqual(mutations, [])
})

test('runGhostSweep rejects a complete retry that finishes after the budget', () => {
  const mutations = []
  let listingCalls = 0
  const times = [0, 1000, 31000]
  const io = {
    readJson: () => {
      listingCalls += 1
      return listingCalls === 1
        ? { total_count: 2, workflow_runs: [ghost({})] }
        : { total_count: 1, workflow_runs: [ghost({})] }
    },
    recordMissing: () => true,
    cancelRun: (...args) => mutations.push(['cancel', ...args]),
    deleteRun: (...args) => mutations.push(['delete', ...args]),
    sleep: () => {},
    clock: () => times.shift() ?? 31000,
    log: () => {},
  }

  assert.throws(() => runGhostSweep({ repo: 'acme/widgets', io, nowMs: GHOST_NOW }), /retry finished after its/)
  assert.equal(listingCalls, 2)
  assert.deepEqual(mutations, [])
})

test('runGhostSweep does not retry when the listing retry budget would be exceeded', () => {
  const sleeps = []
  const mutations = []
  let listingCalls = 0
  let clockCalls = 0
  const io = {
    readJson: () => {
      listingCalls += 1
      return { total_count: 2, workflow_runs: [ghost({})] }
    },
    recordMissing: () => true,
    cancelRun: (...args) => mutations.push(['cancel', ...args]),
    deleteRun: (...args) => mutations.push(['delete', ...args]),
    sleep: ms => sleeps.push(ms),
    clock: () => clockCalls++ === 0 ? 0 : 26000,
    log: () => {},
  }

  assert.throws(
    () => runGhostSweep({ repo: 'acme/widgets', io, nowMs: GHOST_NOW }),
    /incomplete queued run listing .*after 1 attempt/,
  )
  assert.equal(listingCalls, 1)
  assert.deepEqual(sleeps, [])
  assert.deepEqual(mutations, [])
})

test('runGhostSweep retries incomplete survivor verification and fails closed if it stays incomplete', async t => {
  await t.test('recovers when the second verification listing is complete', () => {
    const sleeps = []
    let listingCalls = 0
    const mutations = []
    const io = {
      readJson: args => {
        if (args[1].includes('/jobs?')) return { total_count: 0 }
        listingCalls += 1
        if (listingCalls === 1) return { total_count: 1, workflow_runs: [ghost({})] }
        if (listingCalls === 2) return { total_count: 2, workflow_runs: [ghost({})] }
        return { total_count: 0, workflow_runs: [] }
      },
      recordMissing: () => true,
      cancelRun: (_, id) => mutations.push(['cancel', id]),
      deleteRun: (_, id) => mutations.push(['delete', id]),
      sleep: ms => sleeps.push(ms),
      clock: () => 0,
      log: () => {},
    }

    const result = runGhostSweep({ repo: 'acme/widgets', io, nowMs: GHOST_NOW })

    assert.equal(listingCalls, 3)
    assert.deepEqual(sleeps, [DEFAULT_LISTING_RETRY_DELAY_MS])
    assert.deepEqual(mutations, [['cancel', 9001], ['delete', 9001]])
    assert.deepEqual(result.remaining, [])
  })

  await t.test('throws when the second verification listing is still incomplete', () => {
    const sleeps = []
    let listingCalls = 0
    const mutations = []
    const io = {
      readJson: args => {
        if (args[1].includes('/jobs?')) return { total_count: 0 }
        listingCalls += 1
        return listingCalls === 1
          ? { total_count: 1, workflow_runs: [ghost({})] }
          : { total_count: 2, workflow_runs: [ghost({})] }
      },
      recordMissing: () => true,
      cancelRun: (_, id) => mutations.push(['cancel', id]),
      deleteRun: (_, id) => mutations.push(['delete', id]),
      sleep: ms => sleeps.push(ms),
      clock: () => 0,
      log: () => {},
    }

    assert.throws(() => runGhostSweep({ repo: 'acme/widgets', io, nowMs: GHOST_NOW }), /incomplete queued run listing/)
    assert.equal(listingCalls, 3)
    assert.deepEqual(sleeps, [DEFAULT_LISTING_RETRY_DELAY_MS])
    assert.deepEqual(mutations, [['cancel', 9001], ['delete', 9001]])
  })
})

test('runGhostSweep does not retry a queued listing without an array of workflow_runs', () => {
  const sleeps = []
  let listingCalls = 0
  const io = {
    readJson: () => {
      listingCalls += 1
      return { total_count: 1 }
    },
    sleep: ms => sleeps.push(ms),
    clock: () => 0,
    log: () => {},
  }

  assert.throws(() => runGhostSweep({ repo: 'acme/widgets', io }), /queued run listing did not return workflow_runs/)
  assert.equal(listingCalls, 1)
  assert.deepEqual(sleeps, [])
})

test('runGhostSweep validates retry options before reading queued runs', () => {
  assert.equal(DEFAULT_LISTING_RETRY_BUDGET_MS, 30 * 1000)
  const invalidOptions = [
    ['listingMaxRetries', -1, /invalid listingMaxRetries/],
    ['listingMaxRetries', 1.5, /invalid listingMaxRetries/],
    ['listingRetryDelayMs', -1, /invalid listingRetryDelayMs/],
    ['listingRetryDelayMs', Infinity, /invalid listingRetryDelayMs/],
    ['listingRetryBudgetMs', -1, /invalid listingRetryBudgetMs/],
    ['listingRetryBudgetMs', NaN, /invalid listingRetryBudgetMs/],
  ]

  for (const [name, value, error] of invalidOptions) {
    let listingCalls = 0
    const io = { readJson: () => { listingCalls += 1 } }
    assert.throws(
      () => runGhostSweep({ repo: 'acme/widgets', io, [name]: value }),
      error,
    )
    assert.equal(listingCalls, 0)
  }
})
