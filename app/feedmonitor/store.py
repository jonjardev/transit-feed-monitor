"""Keep the latest check result for each feed in Firestore."""

from google.api_core.retry import Retry
from google.cloud import firestore

from .feeds import CheckResult

COLLECTION = "feeds"
# The client retries for minutes by default. Give up sooner, so that requests
# return an error before the 10-second uptime check times out.
LIMITS = {"timeout": 3, "retry": Retry(timeout=6, maximum=2)}


class FirestoreStore:
    def __init__(self) -> None:
        self._collection = firestore.Client().collection(COLLECTION)

    def save(self, result: CheckResult) -> None:
        self._collection.document(result.feed).set(result.to_dict(), **LIMITS)

    def load(self) -> dict[str, CheckResult]:
        documents = self._collection.stream(**LIMITS)
        return {d.id: CheckResult(**d.to_dict()) for d in documents}
