#!/usr/bin/env python3
"""Read-only OpenCode usage aggregator for the Quickshell report.

Reads only aggregate token/cost columns from ~/.local/share/opencode/opencode.db
and the token fields of assistant step records. No prompts, file contents, or
message text are read or emitted.
"""

import json
import sqlite3
from collections import defaultdict, deque
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

DB = Path.home() / ".local/share/opencode/opencode.db"
RATE_STATE = Path.home() / ".local/state/rate-guard/state.json"
RATE_LOG = Path.home() / ".local/state/rate-guard/requests.jsonl"
DAYS = 30
HISTORY_DAYS = 365
WEEKS = 12
MONTHS = 12
DAY_MS = 24 * 60 * 60 * 1000


def day_key(ms):
    return datetime.fromtimestamp((ms or 0) / 1000, tz=timezone.utc).astimezone().strftime("%Y-%m-%d")


def local_dt(ms):
    return datetime.fromtimestamp((ms or 0) / 1000, tz=timezone.utc).astimezone()


def fresh_of(d):
    return d.get("input", 0) + d.get("output", 0) + d.get("reasoning", 0)


def total_of(d):
    return fresh_of(d) + d.get("cache_read", 0) + d.get("cache_write", 0)


def day_record(key, bucket, session_ids):
    fresh = fresh_of(bucket)
    return {
        "date": key,
        "input": bucket.get("input", 0),
        "output": bucket.get("output", 0),
        "reasoning": bucket.get("reasoning", 0),
        "fresh": fresh,
        "cache_read": bucket.get("cache_read", 0),
        "cache_write": bucket.get("cache_write", 0),
        "total": fresh + bucket.get("cache_read", 0) + bucket.get("cache_write", 0),
        "cost": round(bucket.get("cost", 0.0), 6),
        "replies": bucket.get("replies", 0),
        "sessions": len(session_ids),
    }


def rate_guard_snapshot():
    """Aggregate rate-guard request/error/cooldown events and provider state.

    Only counters and status codes are read; no request content is involved.
    """
    now_ms = int(datetime.now().astimezone().timestamp() * 1000)
    by_status = defaultdict(int)
    by_provider = defaultdict(lambda: dict(
        requests=0, responses=0, errors=0, cooldowns=0, waitMs=0,
        lastStatus=None, lastAt=0,
    ))
    cooldowns = defaultdict(lambda: dict(count=0, lastMs=0, lastAt=0))
    recent_errors = deque(maxlen=8)
    requests = responses = errors = cooldown_count = wait_ms = 0
    recent_cutoff = now_ms - DAY_MS

    if RATE_LOG.exists():
        with RATE_LOG.open(encoding="utf-8", errors="replace") as handle:
            for line in handle:
                try:
                    ev = json.loads(line)
                except (ValueError, TypeError):
                    continue
                kind = ev.get("ev")
                provider = ev.get("provider") or "unknown"
                t = ev.get("t") or 0
                p = by_provider[provider]
                if kind == "request":
                    requests += 1
                    p["requests"] += 1
                    waited = ev.get("waitedMs") or 0
                    wait_ms += waited
                    p["waitMs"] += waited
                elif kind == "response":
                    status = int(ev.get("status") or 0)
                    responses += 1
                    p["responses"] += 1
                    p["lastStatus"] = status
                    p["lastAt"] = t
                    if status >= 400:
                        errors += 1
                        p["errors"] += 1
                        by_status[str(status)] += 1
                        if t >= recent_cutoff:
                            recent_errors.appendleft(dict(
                                t=t, at=local_dt(t).isoformat(timespec="seconds"),
                                provider=provider, status=status,
                            ))
                elif kind == "cooldown":
                    cooldown_count += 1
                    p["cooldowns"] += 1
                    c = cooldowns[provider]
                    c["count"] += 1
                    c["lastMs"] = ev.get("ms") or 0
                    c["lastAt"] = t

    provider_rows = []
    state_providers = {}
    if RATE_STATE.exists():
        try:
            state_providers = (json.loads(RATE_STATE.read_text()).get("providers") or {})
        except (ValueError, OSError):
            state_providers = {}
    for name in sorted(set(state_providers) | set(by_provider)):
        s = state_providers.get(name) or {}
        p = by_provider[name]
        c = cooldowns[name]
        rpm = s.get("adaptiveRpm") or s.get("baseRpm") or 0
        cooldown_until = s.get("cooldownUntil") or 0
        cooling = cooldown_until > now_ms
        strikes = s.get("strikes") or 0
        error_rate = p["errors"] / p["responses"] if p["responses"] else 0
        if cooling:
            health = "cooling"
        elif strikes >= 2 or error_rate >= 0.2:
            health = "degraded"
        elif p["responses"]:
            health = "healthy"
        else:
            health = "idle"
        provider_rows.append(dict(
            name=name, rpm=rpm, baseRpm=s.get("baseRpm") or 0,
            strikes=strikes, okStreak=s.get("okStreak") or 0,
            cooldownUntil=cooldown_until,
            cooldownLeftMs=max(0, cooldown_until - now_ms),
            lastCooldownMs=c["lastMs"], cooldownCount=c["count"],
            requests=p["requests"], responses=p["responses"],
            errors=p["errors"], errorRate=round(error_rate, 4),
            waitMs=p["waitMs"], lastStatus=p["lastStatus"],
            lastAt=p["lastAt"], health=health,
        ))
    provider_rows.sort(key=lambda row: (
        {"cooling": 0, "degraded": 1, "healthy": 2, "idle": 3}[row["health"]],
        -row["errors"], row["name"],
    ))

    return dict(
        requests=requests, responses=responses, errors=errors, cooldowns=cooldown_count,
        errorRate=round(errors / responses, 4) if responses else 0,
        byStatus=dict(sorted(by_status.items(), key=lambda kv: -kv[1])),
        rateLimitErrors=by_status.get("429", 0),
        serverErrors=sum(v for k, v in by_status.items() if k.startswith("5")),
        byProvider=[
            dict(name=name, **p, errorRate=round(p["errors"] / p["responses"], 4)
                 if p["responses"] else 0)
            for name, p in sorted(by_provider.items(), key=lambda kv: -kv[1]["errors"])
        ],
        recent=list(recent_errors),
        providers=provider_rows,
        waitMs=wait_ms,
        avgWaitMs=round(wait_ms / requests, 1) if requests else 0,
    )


def period_record(label, keys, by_day, session_ids):
    bucket = {
        "input": 0, "output": 0, "reasoning": 0,
        "cache_read": 0, "cache_write": 0, "cost": 0.0, "replies": 0,
    }
    sessions = set()
    active_days = 0
    for key in keys:
        d = by_day.get(key)
        if not d:
            continue
        for k in bucket:
            bucket[k] += d[k]
        sessions |= session_ids.get(key, set())
        if fresh_of(d) > 0:
            active_days += 1
    fresh = fresh_of(bucket)
    return {
        "label": label,
        "input": bucket["input"],
        "output": bucket["output"],
        "reasoning": bucket["reasoning"],
        "fresh": fresh,
        "cache_read": bucket["cache_read"],
        "cache_write": bucket["cache_write"],
        "total": fresh + bucket["cache_read"] + bucket["cache_write"],
        "cost": round(bucket["cost"], 6),
        "replies": bucket["replies"],
        "sessions": len(sessions),
        "activeDays": active_days,
    }


def main():
    conn = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
    conn.row_factory = sqlite3.Row

    totals = {
        "sessions": conn.execute("SELECT COUNT(*) FROM session_v2").fetchone()[0],
        "replies": 0,
        "input": 0, "output": 0, "reasoning": 0,
        "cache_read": 0, "cache_write": 0, "cost": 0.0,
    }
    by_day = defaultdict(lambda: dict(
        replies=0, input=0, output=0, reasoning=0,
        cache_read=0, cache_write=0, cost=0.0,
    ))
    session_ids = defaultdict(set)
    hourly = [[0] * 24 for _ in range(7)]  # Monday-first, total tokens by weekday/hour
    today_key = datetime.now().astimezone().strftime("%Y-%m-%d")
    today_hourly = [0] * 24
    today_hourly_replies = [0] * 24
    models = defaultdict(lambda: dict(
        steps=0, input=0, output=0, reasoning=0,
        cache_read=0, cache_write=0, cost=0.0,
    ))

    # Aggregate only the token/cost fields of assistant steps. Attribute tokens
    # to the step timestamp so long sessions land on the right day/month.
    for row in conn.execute(
        "SELECT session_id, time_created, "
        "COALESCE(json_extract(data, '$.tokens.input'), 0) AS input, "
        "COALESCE(json_extract(data, '$.tokens.output'), 0) AS output, "
        "COALESCE(json_extract(data, '$.tokens.reasoning'), 0) AS reasoning, "
        "COALESCE(json_extract(data, '$.tokens.cache.read'), 0) AS cache_read, "
        "COALESCE(json_extract(data, '$.tokens.cache.write'), 0) AS cache_write, "
        "COALESCE(json_extract(data, '$.cost'), 0) AS cost "
        "FROM session_message WHERE type = 'assistant'"
    ):
        when = local_dt(row["time_created"])
        key = when.strftime("%Y-%m-%d")
        d = by_day[key]
        for k in ("input", "output", "reasoning", "cache_read", "cache_write", "cost"):
            v = row[k] or 0
            totals[k] += v
            d[k] += v
        fresh = (row["input"] or 0) + (row["output"] or 0) + (row["reasoning"] or 0)
        total = fresh + (row["cache_read"] or 0) + (row["cache_write"] or 0)
        d["replies"] += 1
        totals["replies"] += 1
        session_ids[key].add(row["session_id"])
        hourly[when.weekday()][when.hour] += total
        if key == today_key:
            today_hourly[when.hour] += total
            today_hourly_replies[when.hour] += 1

    # Model breakdown from the model recorded on each assistant step. Using the
    # session's final/current model would misattribute tokens in mixed sessions.
    for row in conn.execute(
        "SELECT COALESCE(json_extract(data, '$.model.id'), 'unknown') AS id, "
        "COALESCE(json_extract(data, '$.model.providerID'), '') AS provider, "
        "COALESCE(json_extract(data, '$.model.variant'), '') AS variant, "
        "COALESCE(json_extract(data, '$.tokens.input'), 0) AS input, "
        "COALESCE(json_extract(data, '$.tokens.output'), 0) AS output, "
        "COALESCE(json_extract(data, '$.tokens.reasoning'), 0) AS reasoning, "
        "COALESCE(json_extract(data, '$.tokens.cache.read'), 0) AS cache_read, "
        "COALESCE(json_extract(data, '$.tokens.cache.write'), 0) AS cache_write, "
        "COALESCE(json_extract(data, '$.cost'), 0) AS cost "
        "FROM session_message WHERE type = 'assistant'"
    ):
        key = (row["id"] or "unknown", row["provider"] or "", row["variant"] or "")
        m = models[key]
        m["steps"] += 1
        for k in ("input", "output", "reasoning", "cache_read", "cache_write", "cost"):
            m[k] += row[k] or 0

    today = datetime.now().astimezone().replace(hour=0, minute=0, second=0, microsecond=0)
    start30 = today - timedelta(days=DAYS - 1)
    starth = today - timedelta(days=HISTORY_DAYS - 1)

    def keys_between(start, count):
        return [(start + timedelta(days=i)).strftime("%Y-%m-%d") for i in range(count)]

    daily_keys = keys_between(start30, DAYS)
    history_keys = keys_between(starth, HISTORY_DAYS)
    daily = [day_record(k, by_day.get(k, {}), session_ids.get(k, set())) for k in daily_keys]
    history = [day_record(k, by_day.get(k, {}), session_ids.get(k, set())) for k in history_keys]

    def week_key(key):
        return date.fromisoformat(key).isocalendar()[:2]

    week_groups = defaultdict(list)
    month_groups = defaultdict(list)
    for key in history_keys:
        week_groups[week_key(key)].append(key)
        month_groups[key[:7]].append(key)

    week_keys = sorted(week_groups)[-WEEKS:]
    month_keys = sorted(month_groups)[-MONTHS:]
    week_labels = ["W%02d" % k[1] for k in week_keys]
    month_labels = [datetime.strptime(k, "%Y-%m").strftime("%b") for k in month_keys]
    weekly = [period_record(w, week_groups[k], by_day, session_ids)
              for w, k in zip(week_labels, week_keys)]
    monthly = [period_record(m, month_groups[k], by_day, session_ids)
               for m, k in zip(month_labels, month_keys)]

    weekday_weeks = [[0] * len(week_keys) for _ in range(7)]
    week_index = {k: i for i, k in enumerate(week_keys)}
    day_months = [[0] * len(month_keys) for _ in range(31)]
    month_index = {k: i for i, k in enumerate(month_keys)}
    for key, d in by_day.items():
        total = total_of(d)
        wk = week_key(key)
        if wk in week_index:
            weekday_weeks[date.fromisoformat(key).weekday()][week_index[wk]] = total
        mk = key[:7]
        if mk in month_index:
            day_months[int(key[8:10]) - 1][month_index[mk]] = total

    rate_guard = rate_guard_snapshot()
    out = {
        "generatedAt": datetime.now().astimezone().isoformat(timespec="seconds"),
        "days": DAYS,
        "historyDays": HISTORY_DAYS,
        "totals": totals,
        "totalTokens": total_of(totals),
        "errors": rate_guard,
        "errorTotals": {k: rate_guard[k] for k in (
            "requests", "responses", "errors", "cooldowns", "errorRate",
            "rateLimitErrors", "serverErrors",
        )},
        "providers": rate_guard["providers"],
        "daily": daily,
        "history": history,
        "weekly": weekly,
        "monthly": monthly,
        "hourly": hourly,
        "todayHourly": today_hourly,
        "todayHourlyReplies": today_hourly_replies,
        "weekLabels": week_labels,
        "monthLabels": month_labels,
        "weekdayWeeks": weekday_weeks,
        "dayMonths": day_months,
        "models": [
            dict(
                model=(k[1] + "/" if k[1] else "") + k[0] + ("#" + k[2] if k[2] else ""),
                id=k[0], providerID=k[1], variant=k[2],
                total=total_of(v), **v,
            )
            for k, v in sorted(models.items(), key=lambda kv: total_of(kv[1]), reverse=True)
        ],
    }
    print(json.dumps(out, separators=(",", ":")))


if __name__ == "__main__":
    main()
