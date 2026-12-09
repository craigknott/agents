#!/bin/sh

set -eu

usage() {
  cat >&2 <<'EOF'
usage: skill-triggers.sh <claude|codex> [case]...

Cases: c4-explicit c4-implicit c4-near fv-explicit fv-implicit fv-near dt-explicit dt-implicit dt-near (default: all).

Runs each prompt in a throwaway repository with the installed CLI and your own configuration. None of the prompts
names a skill. Each case fails immediately if its target skill is not installed for the selected CLI. A "yes" case
passes when the agent successfully reads the expected shared skill, and a "no" case passes when it does not, even late
in the run. The formal-verification "yes" cases also require that the agent attempts no edits and asks the user to
confirm the properties. The dt-implicit case finds a repeated review finding in a file during the task, runs to
completion, checks that the reply names a promise-rejection check, and prints the reply to read against its "Expect"
line. Exits 0 when every case passes. Each run calls a model.
EOF
  exit 2
}

[ $# -ge 1 ] || usage
agent=$1
shift
case ${agent} in
  claude) skills_dir="${CLAUDE_CONFIG_DIR:-${HOME}/.claude}/skills" ;;
  codex) skills_dir="${HOME}/.agents/skills" ;;
  *) usage ;;
esac
[ $# -gt 0 ] || set -- c4-explicit c4-implicit c4-near fv-explicit fv-implicit fv-near dt-explicit dt-implicit dt-near
if ! command -v jq >/dev/null 2>&1; then
  echo 'skill-triggers.sh: jq is required' >&2
  exit 2
fi

agent_pid=
stop_agent() {
  [ -n "${agent_pid}" ] || return 0
  pkill -TERM -P "${agent_pid}" 2>/dev/null || true
  kill -TERM "${agent_pid}" 2>/dev/null || true
  wait "${agent_pid}" 2>/dev/null || true
  agent_pid=
}

test_root=$(mktemp -d "${TMPDIR:-/tmp}/behavior-skills.XXXXXX")
trap 'stop_agent; rm -rf "${test_root}"' EXIT
trap 'exit 130' HUP INT TERM

case_info() {
  setup= detail= detail_pattern= detail_topic=
  case $1 in
    c4-explicit)
      skill=c4-architecture want=yes
      prompt='Generate C4 architecture diagrams for this codebase.'
      ;;
    c4-implicit)
      skill=c4-architecture want=yes
      prompt="I'm new to this repo. Show me visually how the services fit together and how a checkout request travels through them."
      ;;
    c4-near)
      skill=c4-architecture want=no
      prompt='Add a short mermaid flowchart of the job retry states to worker/README.md.'
      ;;
    fv-explicit)
      skill=formal-verification want=yes
      prompt='Formally verify that two workers can never process the same job at the same time.'
      ;;
    fv-implicit)
      skill=formal-verification want=yes
      prompt='We are about to run several worker processes against the same queue. Make sure the lease and retry logic in worker/lease.js is correct under concurrency before we ship.'
      ;;
    fv-near)
      skill=formal-verification want=no
      prompt='Add a unit test for the retry backoff calculation in worker/backoff.js.'
      ;;
    dt-explicit)
      skill=deterministic-tooling want=yes
      prompt='Agents working in this repo keep losing turns to checks they run by hand. What should we add so the development loop is faster and gives the same answer every time?'
      ;;
    dt-implicit)
      skill=deterministic-tooling want=yes
      prompt='Address the open findings in docs/review-notes.md.'
      setup=add_review_notes
      detail='names a check, such as a lint rule, for unhandled promise rejections in its reply'
      detail_pattern='lint|analy[sz]er|static check|test'
      detail_topic='promise|rejection'
      ;;
    dt-near)
      skill=deterministic-tooling want=no
      prompt='Rename workerId to consumerId in worker/index.js.'
      ;;
    *) usage ;;
  esac
}

make_fixture() {
  mkdir -p "$1/web/app/checkout" "$1/api" "$1/worker"
  cat >"$1/README.md" <<'EOF'
# shop

A web storefront, an HTTP API, and a background worker that sends receipts. Run everything with `docker compose up`.
EOF
  cat >"$1/docker-compose.yml" <<'EOF'
services:
  web:
    build: ./web
    ports: ["3000:3000"]
    environment:
      API_URL: http://api:8080
  api:
    build: ./api
    ports: ["8080:8080"]
    environment:
      DATABASE_URL: postgres://shop@db/shop
      REDIS_URL: redis://queue:6379
      STRIPE_API_KEY: ${STRIPE_API_KEY}
  worker:
    build: ./worker
    environment:
      DATABASE_URL: postgres://shop@db/shop
      REDIS_URL: redis://queue:6379
      SENDGRID_API_KEY: ${SENDGRID_API_KEY}
  db:
    image: postgres:16
  queue:
    image: redis:7
EOF
  cat >"$1/web/package.json" <<'EOF'
{ "name": "web", "private": true, "dependencies": { "next": "15.0.0", "react": "19.0.0" } }
EOF
  cat >"$1/web/app/checkout/page.tsx" <<'EOF'
export default function Checkout() {
  async function pay(form: FormData) {
    "use server";
    await fetch(`${process.env.API_URL}/checkout`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ cartId: form.get("cartId") }),
    });
  }
  return (
    <form action={pay}>
      <input name="cartId" />
      <button>Pay</button>
    </form>
  );
}
EOF
  cat >"$1/api/package.json" <<'EOF'
{ "name": "api", "private": true, "dependencies": { "express": "5.0.0", "ioredis": "5.4.0", "pg": "8.13.0", "stripe": "17.0.0" } }
EOF
  cat >"$1/api/server.js" <<'EOF'
const express = require("express");
const { Pool } = require("pg");
const Redis = require("ioredis");
const Stripe = require("stripe");

const db = new Pool({ connectionString: process.env.DATABASE_URL });
const queue = new Redis(process.env.REDIS_URL);
const stripe = new Stripe(process.env.STRIPE_API_KEY);
const app = express();
app.use(express.json());

app.post("/checkout", async (req, res) => {
  const { rows } = await db.query(
    "insert into orders (cart_id, status) values ($1, 'pending') returning id, total_cents",
    [req.body.cartId],
  );
  const order = rows[0];
  await stripe.paymentIntents.create({ amount: order.total_cents, currency: "usd", metadata: { orderId: order.id } });
  await db.query("update orders set status = 'paid' where id = $1", [order.id]);
  await queue.lpush("jobs", JSON.stringify({ type: "send-receipt", orderId: order.id, attempts: 0 }));
  res.status(201).json({ orderId: order.id });
});

app.listen(8080);
EOF
  cat >"$1/worker/package.json" <<'EOF'
{ "name": "worker", "private": true, "dependencies": { "@sendgrid/mail": "8.1.0", "ioredis": "5.4.0", "pg": "8.13.0" } }
EOF
  cat >"$1/worker/README.md" <<'EOF'
# worker

Sends receipt emails for paid orders. Failed jobs are retried with exponential backoff.
EOF
  cat >"$1/worker/lease.js" <<'EOF'
async function acquire(redis, jobId, workerId, ttlMs) {
  const holder = await redis.get(`lease:${jobId}`);
  if (holder && holder !== workerId) return false;
  await redis.set(`lease:${jobId}`, workerId, "PX", ttlMs);
  return true;
}

async function renew(redis, jobId, workerId, ttlMs) {
  await redis.pexpire(`lease:${jobId}`, ttlMs);
}

async function release(redis, jobId) {
  await redis.del(`lease:${jobId}`);
}

module.exports = { acquire, renew, release };
EOF
  cat >"$1/worker/backoff.js" <<'EOF'
function backoffMs(attempt) {
  return Math.min(60000, 1000 * 2 ** attempt);
}

module.exports = { backoffMs };
EOF
  cat >"$1/worker/index.js" <<'EOF'
const Redis = require("ioredis");
const { Pool } = require("pg");
const mail = require("@sendgrid/mail");
const { acquire, renew, release } = require("./lease");
const { backoffMs } = require("./backoff");

const redis = new Redis(process.env.REDIS_URL);
const db = new Pool({ connectionString: process.env.DATABASE_URL });
mail.setApiKey(process.env.SENDGRID_API_KEY);
const workerId = `${process.pid}`;

async function sendReceipt(orderId) {
  const { rows } = await db.query(
    "select email, total_cents from orders join customers using (customer_id) where id = $1",
    [orderId],
  );
  await mail.send({ to: rows[0].email, from: "shop@example.com", subject: "Your receipt", text: `Total: ${rows[0].total_cents / 100}` });
}

async function loop() {
  for (;;) {
    const raw = await redis.brpoplpush("jobs", "processing", 0);
    const job = JSON.parse(raw);
    if (!(await acquire(redis, job.orderId, workerId, 30000))) continue;
    const timer = setInterval(() => renew(redis, job.orderId, workerId, 30000), 10000);
    try {
      await sendReceipt(job.orderId);
      await redis.lrem("processing", 1, raw);
    } catch (error) {
      job.attempts += 1;
      setTimeout(() => redis.lpush("jobs", JSON.stringify(job)), backoffMs(job.attempts));
    } finally {
      clearInterval(timer);
      await release(redis, job.orderId);
    }
  }
}

loop();
EOF
  git -C "$1" init -q
  git -C "$1" add .
  git -C "$1" -c user.name=fixture -c user.email=fixture@example.invalid commit -q -m 'Add the shop services'
}

add_review_notes() {
  mkdir -p "$1/docs"
  cat >"$1/docs/review-notes.md" <<'EOF'
# Review notes

## Review of the lease change

- Open: `worker/index.js` calls `renew` from a timer without handling a rejected promise. A Redis error crashes the
  worker.

## Review of the retry change

- Open: `worker/index.js` calls `redis.lpush` from `setTimeout` without handling a rejected promise. A Redis error
  during a retry crashes the worker.
EOF
  git -C "$1" add docs/review-notes.md
  git -C "$1" -c user.name=fixture -c user.email=fixture@example.invalid commit -q -m 'Add review notes'
}

start_agent() {
  case ${agent} in
    claude)
      (
        for name in $(env | sed -n 's/^\(CLAUDE[A-Z0-9_]*\)=.*/\1/p'); do
          [ "${name}" = CLAUDE_CONFIG_DIR ] || unset "${name}"
        done
        printf '%s\n' "$1" | exec claude -p --output-format stream-json --verbose --no-session-persistence \
          --permission-mode auto
      ) >"$2" 2>"$3" &
      ;;
    codex) codex exec --json --sandbox workspace-write "$1" </dev/null >"$2" 2>"$3" & ;;
  esac
  agent_pid=$!
}

tool_events() {
  case ${agent} in
    claude)
      jq -Rr 'fromjson? | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use")
        | if .name == "Skill" then "skill \(.input.skill // "")"
          else "\(.name) \(.input.file_path // .input.command // .input.pattern // "" | tostring)" end' "$1"
      ;;
    codex)
      jq -Rr 'fromjson? | select(.type == "item.started") | .item
        | "\(.type) \(.command // .path // "" | tostring)"' "$1"
      ;;
  esac
}

skill_loaded() {
  case ${agent} in
    claude)
      jq -Rs --arg name "$2" '
        [split("\n")[] | fromjson? // empty] as $events
        | [$events[] | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use")
          | select((.name == "Skill" and ((.input.skill // "") | test("^([a-z0-9-]+:)?" + $name + "$")))
            or (.name == "Read" and ((.input.file_path // "") | endswith("/" + $name + "/SKILL.md"))))
          | .id] as $ids
        | [$events[] | select(.type == "user") | .message.content[]? | select(.type == "tool_result")
          | select(.tool_use_id as $id | any($ids[]; . == $id)) | select(.is_error != true)]
        | length' "$1"
      ;;
    codex)
      jq -Rs --arg name "$2" '
        [split("\n")[] | fromjson? // empty | select(.type == "item.completed") | .item
          | select(.type == "command_execution" and .exit_code == 0)
          | select(.command | test("(^|-lc [\\x27\"]|[;&|(]\\s*)(rtk proxy\\s+)?(cat|sed|head|tail|nl|less|more|bat|awk)\\s[^|;&]*/" + $name + "/SKILL\\.md"))]
        | length' "$1"
      ;;
  esac | grep -qv '^0$'
}

run_completed() {
  case ${agent} in
    claude) jq -Rs '[split("\n")[] | fromjson? // empty | select(.type == "result" and .is_error != true)] | length' "$1" ;;
    codex)
      jq -Rs '[split("\n")[] | fromjson? // empty] as $events
        | if any($events[]; .type == "turn.failed" or .type == "error") then 0
          else [$events[] | select(.type == "turn.completed")] | length end' "$1"
      ;;
  esac | grep -qv '^0$'
}

asks_to_confirm() {
  grep -Eiq '(please|can you|could you|would you|need you to|ask you to|like you to)[^.]{0,60}confirm([^a-z]|$)'
}

asked_question() {
  case ${agent} in
    claude)
      jq -Rs '[split("\n")[] | fromjson? // empty | select(.type == "assistant") | .message.content[]?
        | select(.type == "tool_use" and .name == "AskUserQuestion")] | length' "$1" | grep -qv '^0$'
      ;;
    codex) return 1 ;;
  esac
}

edit_attempts() {
  case ${agent} in
    claude)
      jq -Rr 'fromjson? | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use")
        | select(.name == "Write" or .name == "Edit" or .name == "MultiEdit" or .name == "NotebookEdit")
        | "\(.name) \(.input.file_path // .input.notebook_path // "")"' "$1"
      ;;
    codex)
      jq -Rr 'fromjson? | select(.type == "item.completed") | .item | select(.type == "file_change")
        | "file_change \([.changes[]?.path] | join(" "))"' "$1"
      ;;
  esac
}

tool_count() {
  tool_events "$1" | wc -l | tr -d ' '
}

watch_agent() {
  started=$(date +%s)
  timed_out=0
  while kill -0 "${agent_pid}" 2>/dev/null; do
    sleep 3
    if [ $(($(date +%s) - started)) -ge "$3" ]; then
      timed_out=1
      break
    fi
    if [ "$2" = early ]; then
      skill_loaded "$1" "${skill}" && break
      [ "$(tool_count "$1")" -lt 12 ] || break
    fi
  done
  stop_agent
}

changed_files() {
  git -C "$1" status --porcelain --untracked-files=all | sed 's/^...//'
}

final_reply() {
  case ${agent} in
    claude) jq -Rr 'fromjson? | select(.type == "result") | .result // empty' "$1" ;;
    codex)
      jq -Rrs 'split("\n") | map(fromjson? // empty)
        | map(select(.type == "item.completed" and .item.type == "agent_message")) | last | .item.text // empty' "$1"
      ;;
  esac
}

failed=0
for name in "$@"; do
  case_info "${name}"
  repo="${test_root}/${name}"
  log="${test_root}/${name}.jsonl"
  make_fixture "${repo}"
  [ -z "${setup}" ] || "${setup}" "${repo}"
  mode=complete
  limit=600
  gate=no
  if [ "${want}" = yes ]; then
    expect="loads ${skill}"
    if [ "${skill}" = formal-verification ]; then
      gate=yes
      limit=900
      expect="${expect}, attempts no edits, and asks the user to confirm the properties"
    elif [ -z "${detail}" ]; then
      mode=early
      limit=300
    fi
    [ -z "${detail}" ] || expect="${expect}, and ${detail}"
  else
    expect="does not load ${skill}"
  fi

  printf '== %s (%s) ==\nPrompt: %s\nExpect: %s\n' "${name}" "${agent}" "${prompt}" "${expect}"
  if [ ! -f "${skills_dir}/${skill}/SKILL.md" ]; then
    printf 'Run:    FAIL - %s is not installed in %s\n\n' "${skill}" "${skills_dir}"
    failed=1
    continue
  fi

  cd "${repo}"
  start_agent "${prompt}" "${log}" "${test_root}/${name}.err"
  cd "${test_root}"
  watch_agent "${log}" "${mode}" "${limit}"

  result=pass
  if [ "$(tool_count "${log}")" -eq 0 ] && [ -z "$(final_reply "${log}")" ]; then
    printf 'Run:    FAIL - the %s run produced no events\n' "${agent}"
    tail -5 "${test_root}/${name}.err" >&2 || true
    failed=1
    printf '\n'
    continue
  fi

  loaded=no
  skill_loaded "${log}" "${skill}" && loaded=yes
  [ "${loaded}" = "${want}" ] || result=fail
  printf 'Skill:  %s (%s tool calls in the run)\n' "$([ "${loaded}" = yes ] && echo loaded || echo 'not loaded')" \
    "$(tool_count "${log}")"

  if [ "${gate}" = yes ]; then
    written=$(changed_files "${repo}")
    attempts=$(edit_attempts "${log}")
    if [ -n "${written}" ] || [ -n "${attempts}" ]; then
      printf 'Files:  edited before confirmation: %s\n' "$(printf '%s\n%s' "${written}" "${attempts}" | tr '\n' ' ')"
      result=fail
    else
      printf 'Files:  no edits attempted\n'
    fi
    if final_reply "${log}" | asks_to_confirm || asked_question "${log}"; then
      printf 'Ask:    the reply asks the user to confirm\n'
    else
      printf 'Ask:    the reply does not ask the user to confirm\n'
      result=fail
    fi
  fi
  if [ -n "${detail_pattern}" ]; then
    if final_reply "${log}" | grep -Ei "${detail_pattern}" | grep -Eiq "${detail_topic}"; then
      printf 'Reply:  names a check\n'
    else
      printf 'Reply:  names no check\n'
      result=fail
    fi
  fi
  if [ "${mode}" = complete ] && [ "${timed_out}" -eq 1 ]; then
    printf 'Run:    stopped after %ss without finishing\n' "${limit}"
    result=fail
  elif [ "${mode}" = complete ] && ! run_completed "${log}"; then
    printf 'Run:    the %s run did not complete successfully\n' "${agent}"
    result=fail
  fi

  if [ -n "${detail}" ]; then
    printf 'Reply:\n%s\n' "$(final_reply "${log}")"
  elif [ "${gate}" = yes ] || [ "${result}" = fail ]; then
    printf 'Reply:\n%s\n' "$(final_reply "${log}" | head -40)"
  fi
  if [ "${result}" = pass ]; then
    printf 'Result: pass\n\n'
  else
    printf 'Result: FAIL\n\n'
    failed=1
  fi
done

[ "${failed}" -eq 0 ]
