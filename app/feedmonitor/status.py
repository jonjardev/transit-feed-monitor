"""Turn stored check results into the status shown to the public."""

from .feeds import FEEDS, CheckResult

# Checks run every 5 minutes. After three misses we no longer trust the result.
UNKNOWN_AFTER_SECONDS = 900


def describe(name: str, result: CheckResult | None, now: int, stale_after: int) -> dict:
    if result is None:
        return {"feed": name, "status": "unknown"}

    if now - result.checked_at > UNKNOWN_AFTER_SECONDS:
        status = "unknown"
    elif result.error:
        status = "error"
    elif result.age_seconds > stale_after:
        status = "stale"
    else:
        status = "fresh"

    return {
        "feed": name,
        "status": status,
        "age_seconds": result.age_seconds,
        "entity_count": result.entity_count,
        "error": result.error,
        "checked_at": result.checked_at,
    }


def describe_all(results: dict[str, CheckResult], now: int, stale_after: int) -> list[dict]:
    return [describe(name, results.get(name), now, stale_after) for name in FEEDS]
