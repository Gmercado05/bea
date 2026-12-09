"""Rank demo routes, aggregate community reports, and manage a simulated walk."""

from collections import defaultdict
from heapq import heappop, heappush
from math import ceil
from time import time
from uuid import uuid4

from bea.data import (
    CATEGORIES,
    CONTACTS,
    DEFAULT_DESTINATION,
    DEFAULT_ORIGIN,
    EDGES,
    NODES,
    PLACES,
    REPORTERS,
)


DEFAULT_HOUR = 23
CHECK_IN_INTERVAL = 180
REPLY_WINDOW = 45
PLAYBACK_STEP = 12
REPORT_THRESHOLD = 3
LOW_SCORE = 47

ROUTE_NAMES = {
    "garden_path": "Campus Shortcut",
    "library_walk": "Library Walk",
    "university_west": "University Avenue",
}
WALK_ACTIONS = {"advance", "step", "okay", "unsafe", "arrive", "end", "emergency"}


class DemoError(ValueError):
    """An input or action error the interface can display."""


class Engine:
    def __init__(self, repository, clock=time):
        self.repository = repository
        self.clock = clock
        self.repository.initialize(self.clock())

    def catalog(self):
        return {
            "nodes": NODES,
            "segments": EDGES,
            "places": PLACES,
            "categories": CATEGORIES,
            "reporters": REPORTERS,
            "contacts": CONTACTS,
            "default_origin": DEFAULT_ORIGIN,
            "default_destination": DEFAULT_DESTINATION,
            "default_hour": DEFAULT_HOUR,
        }

    def routes(self, origin, destination, hour=DEFAULT_HOUR):
        routes = self._route_options(origin, destination, hour)
        visible = routes[:3]
        if not any(route["quickest"] for route in visible):
            visible[-1] = next(route for route in routes if route["quickest"])
        return visible

    def _route_options(self, origin, destination, hour):
        if origin not in PLACES or destination not in PLACES:
            raise DemoError("Choose a start and destination from the campus list.")
        if origin == destination:
            raise DemoError("Choose a destination different from your starting point.")
        hour = _parse_hour(hour)
        groups = self.reports()
        reports_by_edge = defaultdict(int)
        for group in groups:
            if group["verified"]:
                reports_by_edge[group["segment_id"]] += 1

        conditions = {
            edge_id: _edge_conditions(edge, hour, reports_by_edge[edge_id])
            for edge_id, edge in EDGES.items()
        }
        routes = [
            _describe_route(node_ids, edge_ids, minutes, conditions)
            for node_ids, edge_ids, minutes in _candidate_paths(origin, destination)
        ]
        if not routes:
            raise DemoError("There is no demo route between these places.")

        fastest = min(routes, key=lambda route: route["minutes"])
        routes.sort(key=lambda route: (len(route["flags"]), -route["score"], route["minutes"]))
        routes[0]["recommended"] = True
        fastest["quickest"] = True
        return routes

    def reports(self):
        return _group_reports(self.repository.reports(self.clock()))

    def add_report(self, segment_id, category, note="", reporter="isabel"):
        if not isinstance(segment_id, str) or segment_id not in EDGES:
            raise DemoError("Choose a location for the report.")
        if not isinstance(category, str) or category not in CATEGORIES:
            raise DemoError("Choose the type of concern you noticed.")
        if not isinstance(reporter, str) or reporter not in REPORTERS:
            raise DemoError("Only verified demo profiles can submit reports.")
        if not isinstance(note, str) or len(note) > 280:
            raise DemoError("Keep your note to 280 characters or fewer.")

        now = self.clock()
        added_report = self.repository.add_report(segment_id, category, reporter, note.strip(), now)
        reports = self.repository.reports(now)
        if added_report not in reports:
            raise DemoError("The demo changed while saving. Submit your report again.")
        return next(
            group for group in _group_reports(reports)
            if group["segment_id"] == segment_id and group["category"] == category
        )

    def start_walk(self, origin, destination, route_id, mode="flagged", contact="maria", hour=DEFAULT_HOUR,
                   share_location=True):
        if type(share_location) is not bool:
            raise DemoError("Choose whether to include your location in the demo alert.")
        if mode not in ("flagged", "timed", "off"):
            raise DemoError("Choose a check-in mode for your walk.")
        if not isinstance(contact, str) or contact not in CONTACTS:
            raise DemoError("Choose a trusted contact for your walk.")
        route = next(
            (route for route in self._route_options(origin, destination, hour) if route["id"] == route_id),
            None,
        )
        if route is None:
            raise DemoError("Select one of the routes to start your walk.")

        now = self.clock()

        def start(current):
            _sync_walk(current, now)
            if current and current["status"] in ("walking", "check_in"):
                raise DemoError("Finish or end your current walk before starting another.")
            walk = {
                "id": uuid4().hex,
                "status": "walking",
                "route": route,
                "origin": origin,
                "destination": destination,
                "mode": mode,
                "contact": contact,
                "contact_name": CONTACTS[contact],
                "share_location": share_location,
                "duration_seconds": sum(round(EDGES[edge_id]["minutes"] * 60) for edge_id in route["segments"]),
                "started_at": now,
                "time_offset": 0,
                "next_prompt": 0,
                "last_check_in": None,
                "alerts": [],
                "ended_at_seconds": None,
            }
            walk["schedule"] = _check_in_schedule(walk)
            return _sync_walk(walk, now)

        return _walk_snapshot(self.repository.mutate_walk(start), now)

    def get_walk(self):
        now = self.clock()
        walk = self.repository.mutate_walk(lambda current: _sync_walk(current, now))
        return _walk_snapshot(walk, now)

    def walk_action(self, action):
        if not isinstance(action, str) or action not in WALK_ACTIONS:
            raise DemoError("Choose an available walk action.")
        now = self.clock()

        def update(walk):
            _sync_walk(walk, now)
            if walk is None:
                raise DemoError("Start a walk first.")
            if walk["status"] in ("arrived", "ended"):
                if action in ("arrive", "end", "step"):
                    return walk
                raise DemoError("This walk has already finished.")

            elapsed = _elapsed_seconds(walk, now)
            prompt = _next_prompt(walk)
            if action in ("advance", "step"):
                target = prompt["at"] if prompt else walk["duration_seconds"]
                if walk["status"] == "check_in":
                    if action == "step":
                        return walk
                    target += REPLY_WINDOW
                elif action == "step":
                    target = min(target, elapsed + PLAYBACK_STEP)
                walk["time_offset"] += max(0, target - elapsed)
            elif action == "okay":
                if walk["status"] != "check_in":
                    raise DemoError("There is no open check-in to answer.")
                walk["last_check_in"] = now
                walk["next_prompt"] += 1
            elif action == "unsafe":
                _add_alert(walk, "contact", "feeling_unsafe", elapsed, now)
                if walk["status"] == "check_in":
                    walk["next_prompt"] += 1
            elif action == "emergency":
                _add_alert(walk, "emergency", "emergency_button", elapsed, now)
            elif action == "arrive":
                walk["time_offset"] += walk["duration_seconds"] - elapsed
                _finish_walk(walk, "arrived", walk["duration_seconds"])
            elif action == "end":
                _finish_walk(walk, "ended", elapsed)
            return _sync_walk(walk, now)

        return _walk_snapshot(self.repository.mutate_walk(update), now)

    def reset(self):
        self.repository.reset(self.clock())


def _parse_hour(hour):
    if isinstance(hour, str) and hour.isascii() and hour.isdigit() and len(hour) <= 2:
        hour = int(hour)
    if type(hour) is not int or not 0 <= hour <= 23:
        raise DemoError("Choose an hour between 00:00 and 23:00.")
    return hour


def _candidate_paths(origin, destination):
    """Find short routes without visiting a location twice."""
    neighbors = defaultdict(list)
    for edge_id, edge in EDGES.items():
        neighbors[edge["start"]].append((edge["end"], edge_id))
        neighbors[edge["end"]].append((edge["start"], edge_id))

    queue = [(0, (origin,), ())]
    completed = 0
    max_minutes = None
    while queue and completed < 12:
        minutes, nodes, segments = heappop(queue)
        if max_minutes is not None and minutes > max_minutes:
            break
        if nodes[-1] == destination:
            completed += 1
            if max_minutes is None:
                max_minutes = minutes * 2.25
            yield nodes, segments, round(minutes, 1)
            continue
        for neighbor, edge_id in neighbors[nodes[-1]]:
            if neighbor not in nodes:
                heappush(queue, (minutes + EDGES[edge_id]["minutes"], (*nodes, neighbor), (*segments, edge_id)))


def _edge_conditions(edge, hour, verified_reports):
    lighting = edge["lighting"]
    traffic_factor = 1.15 if 7 <= hour < 20 else 0.75 if hour < 6 else 1
    foot_traffic = min(100, round(edge["foot_traffic"] * traffic_factor))
    closing_hour = edge["businesses_close_hour"] or 24
    open_businesses = edge["businesses"] if 7 <= hour < closing_hour else 0
    base_score = lighting * 0.62 + foot_traffic * 0.28 + min(2, open_businesses) * 5
    score = max(0, base_score - min(verified_reports, 2) * 17)
    return {
        "score": score,
        "lighting": lighting,
        "foot_traffic": foot_traffic,
        "open_businesses": open_businesses,
        "report_count": verified_reports,
        "flagged": score <= LOW_SCORE or bool(verified_reports),
    }


def _describe_route(node_ids, edge_ids, minutes, conditions):
    weights = [EDGES[edge_id]["minutes"] for edge_id in edge_ids]

    def weighted(field):
        total = sum(conditions[edge_id][field] * weight for edge_id, weight in zip(edge_ids, weights))
        return round(total / sum(weights))

    route_name = next((name for edge_id, name in ROUTE_NAMES.items() if edge_id in edge_ids), None)
    if route_name is None:
        longest = max(edge_ids, key=lambda edge_id: EDGES[edge_id]["minutes"])
        route_name = EDGES[longest]["name"]
    return {
        "id": "+".join(edge_ids),
        "name": route_name,
        "minutes": minutes,
        "distance_m": round(minutes * 78 / 10) * 10,
        "score": weighted("score"),
        "lighting": weighted("lighting"),
        "foot_traffic": weighted("foot_traffic"),
        "open_businesses": sum(conditions[edge_id]["open_businesses"] for edge_id in edge_ids),
        "report_count": sum(conditions[edge_id]["report_count"] for edge_id in edge_ids),
        "flags": [edge_id for edge_id in edge_ids if conditions[edge_id]["flagged"]],
        "segment_conditions": [{
            "id": edge_id,
            "score": round(conditions[edge_id]["score"]),
            "lighting": conditions[edge_id]["lighting"],
            "open_businesses": conditions[edge_id]["open_businesses"],
            "verified_reports": conditions[edge_id]["report_count"],
        } for edge_id in edge_ids],
        "segments": list(edge_ids),
        "path": [[NODES[node_id]["x"], NODES[node_id]["y"]] for node_id in node_ids],
        "recommended": False,
        "quickest": False,
    }


def _group_reports(reports):
    grouped = defaultdict(list)
    for report in reports:
        grouped[report["edge_id"], report["category"]].append(report)

    summaries = []
    for (segment_id, category), rows in grouped.items():
        count = len({row["reporter"] for row in rows})
        new_first = sorted(rows, key=lambda row: row["created_at"], reverse=True)
        summaries.append({
            "id": f"{segment_id}:{category}",
            "segment_id": segment_id,
            "segment_name": EDGES[segment_id]["name"],
            "category": category,
            "label": CATEGORIES[category]["label"],
            "point": EDGES[segment_id]["report_point"],
            "count": count,
            "verified": count >= REPORT_THRESHOLD,
            "notes": [row["notes"] for row in new_first if row["notes"]],
            "expires_at": min(row["expires_at"] for row in rows),
            "latest_at": new_first[0]["created_at"],
        })

    return sorted(summaries, key=lambda summary: (not summary["verified"], -summary["latest_at"], summary["id"]))


def _check_in_schedule(walk):
    schedule = []
    if walk["mode"] == "flagged":
        route = walk["route"]
        elapsed = 0
        inside_flag = False
        for edge_id in route["segments"]:
            flagged = edge_id in route["flags"]
            if flagged and not inside_flag:
                schedule.append({"at": elapsed, "reason": "flagged_zone", "segment_id": edge_id})
            inside_flag = flagged
            elapsed += round(EDGES[edge_id]["minutes"] * 60)
    elif walk["mode"] == "timed":
        for elapsed in range(CHECK_IN_INTERVAL, walk["duration_seconds"] - REPLY_WINDOW, CHECK_IN_INTERVAL):
            schedule.append({"at": elapsed, "reason": "scheduled", "segment_id": None})
    return schedule


def _elapsed_seconds(walk, now):
    if walk["ended_at_seconds"] is not None:
        return walk["ended_at_seconds"]
    elapsed = round(now - walk["started_at"] + walk["time_offset"], 3)
    return min(walk["duration_seconds"], max(0, elapsed))


def _walk_location(walk, elapsed):
    route = walk["route"]
    for edge_id, start, finish in zip(route["segments"], route["path"], route["path"][1:]):
        seconds = EDGES[edge_id]["minutes"] * 60
        if elapsed < seconds:
            fraction = elapsed / seconds
            return [round(a + (b - a) * fraction, 2) for a, b in zip(start, finish)], EDGES[edge_id]["name"]
        elapsed -= seconds
    return route["path"][-1], NODES[walk["destination"]]["name"]


def _next_prompt(walk):
    index = walk["next_prompt"]
    return walk["schedule"][index] if index < len(walk["schedule"]) else None


def _add_alert(walk, kind, reason, elapsed, now):
    recipient = walk["contact_name"] if kind == "contact" else "911"
    messages = {
        "missed_check_in": f"Bea created a demo text to {recipient} after a missed check-in.",
        "feeling_unsafe": f"Bea created a demo text to {recipient} after you tapped I feel unsafe.",
        "emergency_button": "Bea simulated placing a call to 911.",
    }
    point, area = _walk_location(walk, elapsed)
    share_location = kind == "contact" and walk.get("share_location", True)
    walk["alerts"].append({
        "kind": kind,
        "recipient": recipient,
        "reason": reason,
        "message": messages[reason],
        "point": point if share_location else None,
        "location_name": area if share_location else None,
        "at": now,
    })


def _finish_walk(walk, status, elapsed):
    walk["status"] = status
    walk["ended_at_seconds"] = elapsed


def _sync_walk(walk, now):
    if walk is None or walk["status"] in ("arrived", "ended"):
        return walk

    elapsed = _elapsed_seconds(walk, now)
    prompt = _next_prompt(walk)
    while prompt and elapsed >= prompt["at"] + REPLY_WINDOW:
        _add_alert(walk, "contact", "missed_check_in", prompt["at"] + REPLY_WINDOW, now)
        walk["next_prompt"] += 1
        prompt = _next_prompt(walk)

    if elapsed >= walk["duration_seconds"]:
        _finish_walk(walk, "arrived", walk["duration_seconds"])
    else:
        walk["status"] = "check_in" if prompt and elapsed >= prompt["at"] else "walking"
    return walk


def _walk_snapshot(walk, now):
    if walk is None:
        return None
    elapsed = _elapsed_seconds(walk, now)
    snapshot = {
        key: walk[key]
        for key in ("id", "status", "route", "origin", "destination", "mode", "contact",
                    "contact_name", "duration_seconds", "last_check_in", "alerts")
    }
    snapshot.update({
        "elapsed_seconds": int(elapsed),
        "progress": round(elapsed / walk["duration_seconds"], 4),
        "point": _walk_location(walk, elapsed)[0],
        "prompt": None,
        "seconds_until_check_in": None,
        "upcoming_flag": None,
        "share_location": walk.get("share_location", True),
    })
    pending = _next_prompt(walk)
    if walk["status"] == "check_in":
        snapshot["prompt"] = {
            "reason": pending["reason"],
            "progress": round(pending["at"] / walk["duration_seconds"], 4),
            "seconds_remaining": max(0, ceil(pending["at"] + REPLY_WINDOW - elapsed)),
            "segment_id": pending["segment_id"],
        }
    elif walk["status"] == "walking" and pending:
        snapshot["seconds_until_check_in"] = max(0, ceil(pending["at"] - elapsed))
        snapshot["upcoming_flag"] = pending["segment_id"]
    return snapshot
