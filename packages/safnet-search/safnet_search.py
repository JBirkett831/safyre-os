"""SearXNG's web app, with its logging cut down so searches are never logged.

SearXNG logs failed engine requests, and engine errors, with the full URL,
which holds the search words. Only its critical messages are kept.
"""

import logging

import searx  # sets up SearXNG's logging

logging.getLogger("searx").setLevel(logging.CRITICAL)

from searx.webapp import app  # noqa: E402  (after the logging change)

__all__ = ["app"]
