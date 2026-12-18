import json

import pytest

from feedmonitor import web
from feedmonitor.feeds import FEEDS, CheckResult

NOW = 1_800_000_000


class FakeStore:
    def __init__(self, *results):
        self.results = {r.feed: r for r in results}
        self.loads = 0
        self.broken = False

    def save(self, result):
        if self.broken:
            raise RuntimeError("database is down")
        self.results[result.feed] = result

    def load(self):
        self.loads += 1
        if self.broken:
            raise RuntimeError("database is down")
        return dict(self.results)


def result(age=10, checked_ago=0, **kwargs):
    checked_at = NOW - checked_ago
    return CheckResult("vehicle_positions", checked_at, checked_at - age, 3, **kwargs)


@pytest.mark.parametrize(
    ("stored", "status"),
    [
        (result(age=300), "fresh"),
        (result(age=301), "stale"),
        (result(checked_ago=901), "unknown"),
        (CheckResult("vehicle_positions", NOW, error="timeout"), "error"),
    ],
)
def test_status(stored, status):
    client = web.create_api(FakeStore(stored), 300, clock=lambda: NOW).test_client()
    feeds = client.get("/api/status").json["feeds"]
    assert [f["status"] for f in feeds] == [status, "unknown"]
    assert client.get("/").status_code == 200


def test_api_caches_reads_then_refreshes():
    now = [NOW]
    store = FakeStore(result())
    client = web.create_api(store, 300, clock=lambda: now[0]).test_client()
    client.get("/api/status")
    client.get("/")
    assert store.loads == 1
    now[0] += web.CACHE_SECONDS
    client.get("/api/status")
    assert store.loads == 2


def test_api_hides_errors_and_has_no_check_route():
    store = FakeStore()
    store.broken = True
    client = web.create_api(store, 300).test_client()
    response = client.get("/api/status")
    assert response.status_code == 503
    assert "database" not in response.text
    assert client.post("/check").status_code == 404


def test_checker_saves_and_logs_each_feed(monkeypatch, capsys):
    def fake_check(name, url, key, now):
        if name == "trip_updates":
            return CheckResult(name, now, error="http_503")
        return CheckResult(name, now, now - 12, 7)

    monkeypatch.setattr(web, "check_feed", fake_check)
    store = FakeStore()
    client = web.create_checker(store, "key", clock=lambda: NOW).test_client()
    assert client.post("/check").status_code == 200
    assert set(store.results) == set(FEEDS)

    # The log-based metrics in modules/monitoring depend on these fields.
    ok, failed = [json.loads(line) for line in capsys.readouterr().out.splitlines()]
    assert (ok["event"], ok["feed"], ok["age_seconds"]) == ("feed_checked", "vehicle_positions", 12)
    assert (failed["event"], failed["error"]) == ("feed_check_failed", "http_503")


def test_checker_does_not_log_success_when_save_fails(monkeypatch, capsys):
    monkeypatch.setattr(web, "check_feed", lambda n, u, k, now: CheckResult(n, now, now, 1))
    store = FakeStore()
    store.broken = True
    client = web.create_checker(store, "key").test_client()
    assert client.post("/check").status_code == 500
    assert "feed_checked" not in capsys.readouterr().out
