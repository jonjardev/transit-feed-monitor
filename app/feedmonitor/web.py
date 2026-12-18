"""Two small web apps built from one image.

ROLE=api      public and read-only; has no access to the STM key
ROLE=checker  private; called by Cloud Scheduler to run the checks
"""

import json
import os
import time

from flask import Flask, jsonify, render_template

from .feeds import FEEDS, check_feed
from .status import describe_all

CACHE_SECONDS = 30


def log(severity: str, event: str, **fields) -> None:
    """Write one JSON line. Cloud Logging parses it into jsonPayload."""
    print(json.dumps({"severity": severity, "event": event, **fields}), flush=True)


def create_api(store, stale_after: int, clock=time.time) -> Flask:
    app = Flask(__name__)
    cache = {"expires": 0.0, "results": {}}

    def current_status() -> list[dict]:
        now = clock()
        # Caps Firestore reads, and so cost, however much traffic arrives.
        if now >= cache["expires"]:
            cache["results"] = store.load()
            cache["expires"] = now + CACHE_SECONDS
        return describe_all(cache["results"], int(now), stale_after)

    @app.get("/")
    def index():
        return render_template(
            "index.html", feeds=current_status(), stale_after=stale_after
        )

    @app.get("/api/status")
    def api_status():
        return jsonify(feeds=current_status())

    @app.errorhandler(Exception)
    def on_error(error):
        code = getattr(error, "code", None)
        if isinstance(code, int) and code < 500:
            return jsonify(error=error.name), code
        log("ERROR", "request_failed", error_type=type(error).__name__)
        return jsonify(error="Status is temporarily unavailable"), 503

    return app


def create_checker(store, api_key: str, clock=time.time) -> Flask:
    app = Flask(__name__)

    @app.post("/check")
    def check():
        results = []
        for name, url in FEEDS.items():
            result = check_feed(name, url, api_key, int(clock()))
            # Save before logging: the alerts watch the log line, so a broken
            # database also shows up as "no successful checks".
            store.save(result)
            if result.error:
                log("WARNING", "feed_check_failed", feed=name, error=result.error)
            else:
                log(
                    "INFO",
                    "feed_checked",
                    feed=name,
                    age_seconds=result.age_seconds,
                    entity_count=result.entity_count,
                )
            results.append({"feed": name, "error": result.error})
        # An upstream failure is a recorded result, not a failure of this app.
        return jsonify(results=results)

    return app


def create_app() -> Flask:
    from .store import FirestoreStore

    role = os.environ["ROLE"]
    if role == "api":
        # Terraform sets this, and uses the same value for the alert.
        return create_api(FirestoreStore(), int(os.environ["STALE_AFTER_SECONDS"]))
    if role == "checker":
        return create_checker(FirestoreStore(), os.environ["STM_API_KEY"].strip())
    raise ValueError(f"Unknown ROLE: {role}")
