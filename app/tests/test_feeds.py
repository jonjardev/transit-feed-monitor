import pytest
import requests
from google.transit import gtfs_realtime_pb2

from feedmonitor import feeds

NOW = 1_800_000_000


def feed_bytes(timestamp=NOW - 20, entities=2):
    message = gtfs_realtime_pb2.FeedMessage()
    message.header.gtfs_realtime_version = "2.0"
    if timestamp:
        message.header.timestamp = timestamp
    for i in range(entities):
        message.entity.add().id = str(i)
    return message.SerializeToString()


def check(monkeypatch, status=200, content=b"", raises=None):
    seen = {}

    def fake_get(url, **kwargs):
        seen.update(kwargs, url=url)
        if raises:
            raise raises
        response = requests.Response()
        response.status_code = status
        response._content = content
        return response

    monkeypatch.setattr(feeds.requests, "get", fake_get)
    return feeds.check_feed("f", "https://example.test", "key", NOW), seen


def test_measures_age_and_counts_entities(monkeypatch):
    result, seen = check(monkeypatch, content=feed_bytes())
    assert (result.age_seconds, result.entity_count, result.error) == (20, 2, None)
    assert seen["headers"] == {"apiKey": "key"}
    assert seen["allow_redirects"] is False


def test_future_timestamp_is_clamped_to_zero(monkeypatch):
    result, _ = check(monkeypatch, content=feed_bytes(timestamp=NOW + 5))
    assert result.age_seconds == 0


@pytest.mark.parametrize(
    ("kwargs", "code"),
    [
        ({"status": 429}, "http_429"),
        ({"status": 302}, "http_302"),
        ({"content": b"<html>not a feed</html>"}, "invalid_feed"),
        ({"content": feed_bytes(timestamp=None)}, "missing_timestamp"),
        ({"raises": requests.Timeout("secret detail")}, "timeout"),
        ({"raises": requests.ConnectionError("secret detail")}, "connection_error"),
    ],
)
def test_failures_become_short_codes(monkeypatch, kwargs, code):
    result, _ = check(monkeypatch, **kwargs)
    assert result.error == code
    assert result.age_seconds is None
