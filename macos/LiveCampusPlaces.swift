/// Apple Maps coordinates for places in the demo.
enum LiveCampusPlaces {
    private typealias Place = UCRTrackingViewController.Place

    private static let places: [String: Place] = [
        "university_village": Place(
            id: "university_village", name: "University Village · Off campus",
            latitude: 33.9769056, longitude: -117.3376965
        ),
        "science_labs": Place(
            id: "science_labs", name: "Science Laboratories 1", latitude: 33.9739382, longitude: -117.3261887
        ),
        "crest_stop": Place(
            id: "crest_stop", name: "UCR at Bannockburn Village Stop", latitude: 33.977373, longitude: -117.331262
        ),
        "library": Place(
            id: "library", name: "Tomás Rivera Library", latitude: 33.9724069, longitude: -117.3273891
        ),
        "student_commons": Place(
            id: "student_commons", name: "Highlander Union Building", latitude: 33.974297, longitude: -117.3288023
        ),
        "market": Place(
            id: "market", name: "The Market at Glen Mor", latitude: 33.9755431, longitude: -117.3210566
        ),
    ]

    private static let universityEntrance = Place(
        id: "university_entrance", name: "University Avenue at Kim Wilcox Drive",
        latitude: 33.9756787, longitude: -117.3319674
    )
    private static let canyonCrestCrossing = Place(
        id: "canyon_crest_crossing", name: "University Avenue at Canyon Crest Drive",
        latitude: 33.9757099, longitude: -117.3311855
    )
    private static let libraryWalkway = Place(
        id: "library_walkway", name: "Rivera Library walkway",
        latitude: 33.972348, longitude: -117.3271038
    )
    private static let lectureHall = Place(
        id: "lecture_hall", name: "University Lecture Hall",
        latitude: 33.9756617, longitude: -117.3283758
    )

    static func find(_ id: String) -> UCRTrackingViewController.Place? {
        places[id]
    }

    static func waypoints(for segments: [String], between origin: UCRTrackingViewController.Place,
                          and destination: UCRTrackingViewController.Place) -> [UCRTrackingViewController.Place] {
        let streets = Set(segments)
        if streets.contains("garden_path") {
            return [lectureHall]
        }
        if streets.contains("library_walk") {
            return origin.id == "library" || destination.id == "library" ? [] : [libraryWalkway]
        }
        if streets.contains("university_west") || streets.contains("university_east") {
            if origin.id == "science_labs" && destination.id == "crest_stop" {
                return [universityEntrance, canyonCrestCrossing]
            }
            if origin.id == "crest_stop" && destination.id == "science_labs" {
                return [canyonCrestCrossing, universityEntrance]
            }
            return [universityEntrance]
        }
        if streets.contains("crest_crossing") {
            return [canyonCrestCrossing]
        }
        return []
    }
}
