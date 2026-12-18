"""Fetch GTFS-realtime feeds and measure how old they are."""

from dataclasses import asdict, dataclass

import requests
from google.protobuf.message import DecodeError
from google.transit import gtfs_realtime_pb2

BASE_URL = "https://api.stm.info/pub/od/gtfs-rt/ic/v2"
FEEDS = {
    "vehicle_positions": f"{BASE_URL}/vehiclePositions",
    "trip_updates": f"{BASE_URL}/tripUpdates",
}
TIMEOUT_SECONDS = 10


@dataclass(frozen=True)
class CheckResult:
    feed: str
    checked_at: int
    feed_timestamp: int | None = None
    entity_count: int | None = None
    # A short code that is safe to publish. Never put exception text here.
    error: str | None = None

    @property
    def age_seconds(self) -> int | None:
        if self.feed_timestamp is None:
            return None
        # Clock skew can put the publisher slightly in the future.
        return max(0, self.checked_at - self.feed_timestamp)

    def to_dict(self) -> dict:
        return asdict(self)


def check_feed(name: str, url: str, api_key: str, now: int) -> CheckResult:
    def failed(code: str) -> CheckResult:
        return CheckResult(feed=name, checked_at=now, error=code)

    try:
        response = requests.get(
            url,
            headers={"apiKey": api_key},
            timeout=TIMEOUT_SECONDS,
            # requests would forward our custom apiKey header to another host.
            allow_redirects=False,
        )
    except requests.Timeout:
        return failed("timeout")
    except requests.RequestException:
        return failed("connection_error")

    if response.status_code != 200:
        return failed(f"http_{response.status_code}")

    message = gtfs_realtime_pb2.FeedMessage()
    try:
        message.ParseFromString(response.content)
    except DecodeError:
        return failed("invalid_feed")
    if not message.header.timestamp:
        return failed("missing_timestamp")

    return CheckResult(
        feed=name,
        checked_at=now,
        feed_timestamp=message.header.timestamp,
        entity_count=len(message.entity),
    )
