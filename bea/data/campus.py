"""Illustrative UCR campus data for the offline investor demo."""

DEFAULT_ORIGIN = "science_labs"
DEFAULT_DESTINATION = "crest_stop"

NODES = {
    "science_labs": {"x": 180, "y": 535, "name": "UCR Science Labs"},
    "lab_corner": {"x": 245, "y": 535, "name": "Science Labs Exit"},
    "west_gate": {"x": 245, "y": 630, "name": "West Campus Gate"},
    "student_commons": {"x": 460, "y": 630, "name": "Student Commons"},
    "university_village": {"x": 92, "y": 630, "name": "University Village · Off campus"},
    "market": {"x": 710, "y": 630, "name": "University Market"},
    "crest_south_corner": {"x": 805, "y": 630, "name": "University and Canyon Crest"},
    "crest_mall": {"x": 805, "y": 390, "name": "Canyon Crest Crossing"},
    "crest_stop": {"x": 805, "y": 195, "name": "Canyon Crest Bus Stop"},
    "walkway": {"x": 360, "y": 465, "name": "Campus Walkway"},
    "garden": {"x": 490, "y": 355, "name": "Garden Path"},
    "north_quad_corner": {"x": 620, "y": 260, "name": "North Quad"},
    "crest_corner": {"x": 730, "y": 195, "name": "North Campus Gate"},
    "arts": {"x": 320, "y": 505, "name": "Arts Walk"},
    "campus_center": {"x": 480, "y": 485, "name": "Campus Center"},
    "library": {"x": 650, "y": 485, "name": "Rivera Library"},
}

PLACES = (
    "science_labs",
    "crest_stop",
    "library",
    "student_commons",
    "market",
    "university_village",
)


def _segment(start, end, name, minutes, lighting, foot_traffic,
             businesses, businesses_close_hour, report_point):
    return {
        "start": start,
        "end": end,
        "name": name,
        "minutes": minutes,
        "lighting": lighting,
        "foot_traffic": foot_traffic,
        "businesses": businesses,
        "businesses_close_hour": businesses_close_hour,
        "report_point": report_point,
    }


# Lighting and foot traffic use a scale of 0 to 100.
# A closing hour of zero means midnight. Paths work in both directions.
EDGES = {
    "village_approach": _segment("university_village", "west_gate", "University Village Approach",
                                  4.0, 77, 73, 2, 22, (168, 630)),
    "lab_exit": _segment("science_labs", "lab_corner", "Science Labs Exit",
                         0.8, 85, 68, 0, 0, (212, 535)),
    "west_gate_approach": _segment("lab_corner", "west_gate", "West Campus Gate",
                                   1.35, 92, 71, 0, 0, (245, 582)),
    "university_west": _segment("west_gate", "student_commons", "University Avenue West",
                                2.5, 98, 83, 1, 0, (350, 630)),
    "university_east": _segment("student_commons", "market", "University Avenue East",
                                2.5, 96, 89, 2, 0, (580, 630)),
    "market_corner": _segment("market", "crest_south_corner", "University Market",
                               1.0, 92, 78, 1, 0, (755, 630)),
    "crest_south": _segment("crest_south_corner", "crest_mall", "Canyon Crest Drive South",
                             1.65, 87, 72, 0, 0, (805, 507)),
    "crest_north": _segment("crest_mall", "crest_stop", "Canyon Crest Drive North",
                             1.2, 89, 71, 0, 0, (805, 293)),
    "campus_walkway": _segment("lab_corner", "walkway", "Campus Walkway",
                                1.5, 61, 39, 0, 0, (321, 489)),
    "garden_path": _segment("walkway", "garden", "Garden Path",
                             1.9, 30, 23, 0, 0, (428, 408)),
    "north_quad": _segment("garden", "north_quad_corner", "North Quad",
                           1.6, 56, 37, 0, 0, (555, 307)),
    "shortcut_exit": _segment("north_quad_corner", "crest_corner", "North Campus Gate",
                               1.4, 69, 46, 0, 0, (675, 228)),
    "bus_stop_link": _segment("crest_corner", "crest_stop", "Bus Stop Approach",
                               0.8, 83, 59, 0, 0, (763, 195)),
    "arts_walk": _segment("lab_corner", "arts", "Arts Walk",
                           0.9, 76, 58, 0, 0, (282, 520)),
    "campus_mall": _segment("arts", "campus_center", "Campus Mall",
                             2.0, 80, 68, 1, 22, (398, 495)),
    "library_walk": _segment("campus_center", "library", "Rivera Library Walk",
                               2.2, 88, 74, 1, 23, (563, 485)),
    "crest_crossing": _segment("library", "crest_mall", "Canyon Crest Crossing",
                                2.9, 77, 59, 0, 0, (724, 440)),
}

CATEGORIES = {
    "streetlight_outage": {"label": "Streetlight outage", "hours": 72},
    "poor_lighting": {"label": "Poor lighting", "hours": 72},
    "low_foot_traffic": {"label": "Low foot traffic", "hours": 24},
    "sidewalk_obstruction": {"label": "Sidewalk obstruction", "hours": 48},
    "safety_concern": {"label": "Safety concern", "hours": 24},
}

REPORTERS = {
    "isabel": "Isabel",
    "maria": "Maria",
    "jordan": "Jordan",
    "sam": "Sam",
    "demo_student": "Taylor",
}

CONTACTS = {"maria": "Maria", "jordan": "Jordan"}

# Reset gives the fictional reports fresh timestamps.
SEED_REPORTS = (
    ("university_east", "streetlight_outage", "maria", "Two fixtures beside the avenue are out.", 3),
    ("university_east", "streetlight_outage", "jordan", "The same stretch was dark after my shift.", 2),
    ("garden_path", "poor_lighting", "maria", "The stretch through the garden is dim.", 4),
    ("garden_path", "poor_lighting", "jordan", "Hard to see the middle of the path.", 3),
    ("garden_path", "poor_lighting", "sam", "Very little light around the bend.", 2),
    ("campus_walkway", "streetlight_outage", "maria", "The light by the bend is out.", 3),
    ("campus_walkway", "streetlight_outage", "jordan", "The same light was out on my walk.", 2),
    ("crest_crossing", "sidewalk_obstruction", "sam", "Part of the sidewalk is blocked.", 1),
)
