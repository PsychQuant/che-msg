"""Offline controls for the native acceptance client's response handling."""
import os
import unittest
from unittest.mock import patch

import test_native

TOOLS = [{"name": name, "annotations": {"readOnlyHint": True}} for name in
         ["get_local_status", "get_chat_history", "search_messages"]]
MARKER = "LINE-LOCAL-EXAMPLE-42"


def response(data):
    return {"result": {"isError": False, "structuredContent": data}}


class PageTests(unittest.TestCase):
    def check(self, problem=None):
        seqs = []
        searches = 0
        reads = 0

        def request(method, params, seq):
            nonlocal reads, searches
            self.assertNotIn(seq, seqs)
            seqs.append(seq)
            self.assertEqual(method, "tools/call")
            if params["name"] == "get_local_status":
                return response({"can_read_messages": True, "line_state": "closed"})
            args = params["arguments"]
            self.assertEqual((args["account_id"], args["chat_id"]), ("a1", "c7"))
            follow = "cursor" in args
            if follow:
                self.assertEqual(args["cursor"], "older")
            if params["name"] == "search_messages":
                searches += 1
                self.assertEqual(args["query"], MARKER)
            else:
                reads += 1
            row = {"message_id": "m1" if follow else "m2", "sent_at": "2026-12-15T12:00:00Z",
                   "text": MARKER if follow else MARKER + " (similar)"}
            result = {"chat_id": "c7", "account_id": "a1", "access_path": "path0",
                      "source": "local-cache", "partial": False, "items": [row],
                      "next_cursor": None if follow else "older"}
            if follow:
                if problem == "changed" and reads == 4 and searches == 0:
                    row["message_id"] = "changed"
                elif problem == "missing":
                    row["text"] = "not here"
                elif problem == "cursor":
                    result["next_cursor"] = "older"
                elif problem == "partial":
                    result["partial"] = True
                elif problem == "chat":
                    result["chat_id"] = "c8"
                elif problem == "duplicate":
                    row["message_id"] = "m2"
            return response(result)

        with patch.dict(os.environ, CHE_LINE_TEST_ACCOUNT_ID="a1", CHE_LINE_TEST_CHAT_ID="c7"), \
                patch.object(test_native, "require_closed"):
            test_native.verify_native(request, TOOLS)
        self.assertEqual((reads, searches), (4, 2))

    def test_follow_all_three_page_sequences(self):
        self.check()

    def test_reject_bad_followup_pages(self):
        for bad in ["changed", "missing", "cursor", "partial", "chat", "duplicate"]:
            with self.subTest(bad=bad), self.assertRaises((ValueError, test_native.Blocked)):
                self.check(bad)


if __name__ == "__main__":
    unittest.main()
