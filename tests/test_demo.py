import tempfile
import unittest
from pathlib import Path

from bea import create_app


class DemoIntegrationTests(unittest.TestCase):
    origin = "science_labs"
    destination = "crest_stop"

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.now = 1_800_000_000
        self.config = {
            "TESTING": True,
            "DATABASE": str(Path(folder.name) / "demo.sqlite"),
            "CLOCK": lambda: self.now,
        }
        self.client = create_app(self.config).test_client()

    def json_response(self, response, status=200):
        self.assertEqual(response.status_code, status, response.get_data(as_text=True))
        return response.get_json()

    def routes(self, hour=23):
        response = self.client.get(
            "/api/routes",
            query_string={"origin": self.origin, "destination": self.destination, "hour": hour},
        )
        return self.json_response(response)["routes"]

    def quickest_route(self):
        return next(route for route in self.routes() if route["quickest"])

    def reports(self):
        return self.json_response(self.client.get("/api/reports"))["reports"]

    def report_walkway(self, reporter="isabel"):
        return self.client.post("/api/reports", json={
            "segment_id": "campus_walkway",
            "category": "streetlight_outage",
            "note": "The light beside the walkway has gone out.",
            "reporter": reporter,
        })

    def start_walk(self, mode="flagged", **settings):
        response = self.client.post("/api/walk", json={
            "origin": self.origin,
            "destination": self.destination,
            "route_id": self.quickest_route()["id"],
            "mode": mode,
            "contact": "maria",
            "hour": 23,
            **settings,
        })
        return self.json_response(response, 201)["walk"]

    def action(self, action):
        response = self.client.post("/api/walk/action", json={"action": action})
        return self.json_response(response)["walk"]

    def current_walk(self):
        return self.json_response(self.client.get("/api/walk"))["walk"]

    def test_home_and_initial_state(self):
        home = self.client.get("/")
        self.assertEqual(home.status_code, 200)
        self.assertIn("Bea", home.get_data(as_text=True))
        self.assertIsNone(self.current_walk())
        self.assertIsInstance(self.json_response(self.client.get("/api/catalog")), dict)
        self.assertTrue(self.reports())

    def test_route_comparison_exposes_time_and_conditions_tradeoff(self):
        routes = self.routes()
        recommended = next(route for route in routes if route["recommended"])
        shortcut = next(route for route in routes if route["quickest"])
        daytime = {route["id"]: route for route in self.routes(hour=14)}

        self.assertGreaterEqual(len(routes), 2)
        self.assertGreater(recommended["minutes"], shortcut["minutes"])
        self.assertGreater(recommended["score"], shortcut["score"])
        self.assertGreater(recommended["lighting"], shortcut["lighting"])
        self.assertGreater(daytime[shortcut["id"]]["score"], shortcut["score"])
        self.assertTrue(shortcut["path"])
        self.assertTrue(shortcut["flags"])

    def test_corroborated_report_changes_route_and_persists_until_expiry(self):
        shortcut = self.quickest_route()
        initial_report = next(report for report in self.reports()
                              if report["segment_id"] == "campus_walkway")
        self.assertEqual(initial_report["count"], 2)
        self.assertFalse(initial_report["verified"])

        report = self.json_response(self.report_walkway(), 201)["report"]
        self.assertEqual(report["count"], 3)
        self.assertTrue(report["verified"])
        self.assertLess(self.quickest_route()["score"], shortcut["score"])
        duplicate = self.json_response(self.report_walkway(), 201)["report"]
        self.assertEqual(duplicate["count"], 3)

        self.client = create_app(self.config).test_client()
        self.assertTrue(any(candidate["id"] == report["id"] for candidate in self.reports()))

        self.now += 71 * 60 * 60
        remaining = next(candidate for candidate in self.reports()
                         if candidate["id"] == report["id"])
        self.assertEqual(remaining["count"], 1)
        self.assertFalse(remaining["verified"])

        self.now += 2 * 60 * 60
        self.assertFalse(any(candidate["id"] == report["id"] for candidate in self.reports()))

    def test_verified_outage_changes_the_recommended_route(self):
        before = self.routes()
        self.assertEqual(before[0]["name"], "University Avenue")
        report = self.json_response(self.client.post("/api/reports", json={
            "segment_id": "university_east",
            "category": "streetlight_outage",
            "reporter": "isabel",
        }), 201)["report"]
        self.assertTrue(report["verified"])
        self.assertEqual(report["count"], 3)
        after = self.routes()
        self.assertEqual(after[0]["name"], "Library Walk")
        avenue = next(route for route in after if route["name"] == "University Avenue")
        self.assertIn("university_east", avenue["flags"])
        self.assertLess(avenue["score"], before[0]["score"])
        segment = next(item for item in avenue["segment_conditions"] if item["id"] == "university_east")
        self.assertEqual(segment["verified_reports"], 1)
        self.now += 73 * 60 * 60
        self.assertEqual(self.routes()[0]["name"], "University Avenue")

    def test_school_verification_requires_a_valid_code_and_gates_reporting(self):
        self.assertNotIn("demo_student", self.json_response(self.client.get("/api/catalog"))["reporters"])
        self.json_response(self.report_walkway("demo_student"), 400)
        self.json_response(self.client.post("/api/demo/verification/start", json={"email": "outside@example.org"}), 400)
        email = self.json_response(self.client.get("/api/catalog"))["demo_student_email"]
        start = "/api/demo/verification/start"
        confirm = "/api/demo/verification/confirm"
        code = self.json_response(self.client.post(start, json={"email": email}))["preview_code"]
        self.json_response(self.client.post(confirm, json={"code": "wrong"}), 400)
        self.now += 301
        self.json_response(self.client.post(confirm, json={"code": code}), 400)
        code = self.json_response(self.client.post(start, json={"email": email}))["preview_code"]
        verified = self.json_response(self.client.post(confirm, json={"code": code}))
        self.assertEqual(verified["id"], "demo_student")
        self.assertIn("demo_student", self.json_response(self.client.get("/api/catalog"))["reporters"])
        report = self.json_response(self.report_walkway("demo_student"), 201)["report"]
        self.assertTrue(report["verified"])
        self.assertEqual(self.client.post("/api/reset", json={}).status_code, 204)
        self.json_response(self.report_walkway("demo_student"), 400)

    def test_contact_alert_omits_location_when_sharing_is_off(self):
        walking = self.start_walk(share_location=False, contact="jordan")
        self.assertFalse(walking["share_location"])
        self.assertTrue(walking["upcoming_flag"])
        self.action("advance")
        alerted = self.action("advance")["alerts"][0]
        self.assertEqual(alerted["recipient"], "Jordan")
        self.assertEqual(alerted["reason"], "missed_check_in")
        self.assertIsNone(alerted["point"])
        self.assertIsNone(alerted["location_name"])
        self.assertEqual(alerted["at"], self.now)
        self.assertEqual(self.current_walk()["alerts"], [alerted])

    def test_off_campus_destination_returns_a_walkable_route(self):
        catalog = self.json_response(self.client.get("/api/catalog"))
        self.assertIn("university_village", catalog["places"])
        data = self.json_response(self.client.get("/api/routes", query_string={
            "origin": "science_labs", "destination": "university_village", "hour": 23,
        }))
        path = data["routes"][0]["segments"]
        self.assertEqual(path[-1], "village_approach")

    def test_flagged_check_in_can_be_answered(self):
        walking = self.start_walk()
        self.assertEqual(walking["status"], "walking")
        self.assertEqual(walking["contact_name"], "Maria")
        self.assertEqual(walking["alerts"], [])

        prompted = self.action("advance")
        self.assertEqual(prompted["status"], "check_in")
        self.assertGreater(prompted["prompt"]["seconds_remaining"], 0)

        checked_in = self.action("okay")
        self.assertEqual(checked_in["status"], "walking")
        self.assertIsNone(checked_in["prompt"])
        self.assertIsNotNone(checked_in["last_check_in"])
        self.assertEqual(checked_in["alerts"], [])

    def test_playback_stops_at_check_in_and_preserves_the_reply_window(self):
        walking = self.start_walk()
        check_in_at = walking["seconds_until_check_in"]
        self.now += check_in_at - 5
        prompted = self.action("step")
        self.assertEqual(prompted["status"], "check_in")
        self.assertEqual(prompted["elapsed_seconds"], check_in_at)
        self.assertEqual(prompted["prompt"]["seconds_remaining"], 45)

        for _ in range(5):
            self.assertEqual(self.action("step"), prompted)

        self.now += 10
        waiting = self.action("step")
        self.assertEqual(waiting["elapsed_seconds"], check_in_at + 10)
        self.assertEqual(waiting["prompt"]["seconds_remaining"], 35)
        self.assertEqual(waiting["prompt"]["progress"], prompted["progress"])
        self.assertEqual(waiting["alerts"], [])
        self.assertEqual(self.action("okay")["status"], "walking")
        self.assertEqual(self.action("step")["elapsed_seconds"], check_in_at + 22)

    def test_playback_with_check_ins_off_stops_at_arrival_or_end(self):
        self.start_walk(mode="off")
        walking = self.action("step")
        self.assertEqual(walking["elapsed_seconds"], 12)
        self.assertIsNone(walking["prompt"])
        self.assertIsNone(walking["seconds_until_check_in"])

        self.now += walking["duration_seconds"] - walking["elapsed_seconds"] - 5
        arrived = self.action("step")
        self.assertEqual(arrived["status"], "arrived")
        self.assertEqual(arrived["elapsed_seconds"], arrived["duration_seconds"])
        self.assertEqual(arrived["progress"], 1)
        self.assertEqual(arrived["alerts"], [])
        self.assertEqual(self.action("step"), arrived)

        self.start_walk(mode="off")
        self.action("step")
        ended = self.action("end")
        self.assertEqual(ended["status"], "ended")
        self.now += 60
        self.assertEqual(self.action("step"), ended)

    def test_missed_check_in_alerts_contact_once_before_arrival(self):
        self.start_walk(mode="timed")
        prompted = self.action("advance")
        self.assertEqual(prompted["status"], "check_in")
        self.assertEqual(prompted["alerts"], [])

        self.now += prompted["prompt"]["seconds_remaining"] + 1
        updated = self.current_walk()
        self.assertEqual(updated["status"], "walking")
        self.assertIsNone(updated["prompt"])
        self.assertEqual(len(updated["alerts"]), 1)
        self.assertEqual(updated["alerts"][0]["kind"], "contact")
        self.assertEqual(updated["alerts"][0]["recipient"], "Maria")
        self.assertTrue(updated["alerts"][0]["point"])
        self.assertEqual(self.current_walk()["alerts"], updated["alerts"])

        arrived = self.action("arrive")
        self.assertEqual(arrived["status"], "arrived")
        self.assertIsNone(arrived["prompt"])
        self.assertEqual(arrived["alerts"], updated["alerts"])

    def test_manual_alerts_and_demo_reset(self):
        original_reports = self.reports()
        self.json_response(self.report_walkway(), 201)
        walking = self.start_walk(mode="off")
        self.assertIsNone(walking["seconds_until_check_in"])

        alerted = self.action("unsafe")
        self.assertEqual(len(alerted["alerts"]), 1)
        self.assertEqual(alerted["alerts"][0]["recipient"], "Maria")

        emergency = self.action("emergency")
        self.assertEqual(len(emergency["alerts"]), 2)
        self.assertEqual(emergency["alerts"][1]["kind"], "emergency")
        self.assertIn("911", emergency["alerts"][1]["recipient"])

        self.assertEqual(self.action("end")["status"], "ended")
        reset = self.client.post("/api/reset", json={})
        self.assertEqual(reset.status_code, 204)
        self.assertIsNone(self.current_walk())
        self.assertEqual(self.reports(), original_reports)

    def test_malformed_and_invalid_requests_return_json_errors(self):
        requests = [
            self.client.get("/api/routes?origin=unknown&destination=unknown&hour=99"),
            self.client.post("/api/reports", json={}),
            self.report_walkway(reporter="unverified"),
            self.client.post("/api/walk", json=[]),
            self.client.post("/api/walk", data="{", content_type="application/json"),
            self.client.post("/api/walk/action", json={"action": "unknown"}),
        ]
        for response in requests:
            with self.subTest(path=response.request.path):
                self.assertTrue(self.json_response(response, 400)["error"])


if __name__ == "__main__":
    unittest.main()
