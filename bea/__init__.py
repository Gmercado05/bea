"""Bea's Flask application and JSON interface."""

from pathlib import Path
from secrets import randbelow, token_hex
from time import time

from flask import Flask, jsonify, render_template, request, session
from werkzeug.exceptions import BadRequest, RequestEntityTooLarge

from .data import Repository
from .engine import DemoError, Engine


DEMO_STUDENT_ID = "demo_student"
DEMO_STUDENT_EMAIL = "taylor@bea-demo.edu"
VERIFICATION_WINDOW = 300
VERIFICATION_ATTEMPTS = 5


def create_app(config=None):
    app = Flask(__name__, instance_relative_config=True)
    app.config.from_mapping(
        DATABASE=Path(app.instance_path) / "bea.sqlite3",
        CLOCK=time,
        SECRET_KEY=token_hex(32),
        MAX_CONTENT_LENGTH=16 * 1024,
        TRUSTED_HOSTS=["localhost", "127.0.0.1", "[::1]"],
    )
    app.config.update(config or {})
    engine = Engine(Repository(app.config["DATABASE"]), clock=app.config["CLOCK"])

    def payload(required, optional=()):
        values = request.get_json(silent=True)
        if not isinstance(values, dict) or not set(required) <= values.keys():
            raise DemoError("Some required fields are missing.")
        if values.keys() - set(required) - set(optional):
            raise DemoError("The request contains unsupported fields.")
        return values

    @app.errorhandler(DemoError)
    @app.errorhandler(BadRequest)
    def invalid_input(error):
        return jsonify(error=str(error)), 400

    @app.errorhandler(RequestEntityTooLarge)
    def too_large(_error):
        return jsonify(error="This request is too large."), 413

    @app.after_request
    def uncached_state(response):
        if request.path.startswith("/api/"):
            response.headers["Cache-Control"] = "no-store"
        return response

    @app.get("/")
    def home():
        return render_template("index.html")

    @app.get("/api/catalog")
    def catalog():
        data = engine.catalog()
        if not session.get("demo_student_verified"):
            data["reporters"] = {key: value for key, value in data["reporters"].items()
                                 if key != DEMO_STUDENT_ID}
        data["demo_student_email"] = DEMO_STUDENT_EMAIL
        return jsonify(data)

    @app.post("/api/demo/verification/start")
    def start_verification():
        email = payload(("email",))["email"]
        if not isinstance(email, str) or email.strip().lower() != DEMO_STUDENT_EMAIL:
            raise DemoError("Use the sample campus address shown in the demo.")
        if session.get("demo_student_verified"):
            raise DemoError("This demo student is already verified.")
        code = f"{randbelow(1_000_000):06d}"
        session["demo_verification"] = {
            "code": code, "expires_at": app.config["CLOCK"]() + VERIFICATION_WINDOW, "attempts": 0
        }
        return jsonify(preview_code=code)

    @app.post("/api/demo/verification/confirm")
    def confirm_verification():
        code = payload(("code",))["code"]
        challenge = session.get("demo_verification")
        if not challenge or challenge["expires_at"] <= app.config["CLOCK"]():
            session.pop("demo_verification", None)
            raise DemoError("The demo code expired. Generate a new one.")
        if not isinstance(code, str) or code.strip() != challenge["code"]:
            challenge["attempts"] += 1
            if challenge["attempts"] >= VERIFICATION_ATTEMPTS:
                session.pop("demo_verification", None)
                raise DemoError("Generate a new demo code to try again.")
            session["demo_verification"] = challenge
            raise DemoError("That code doesn’t match the demo inbox.")
        session.pop("demo_verification", None)
        session["demo_student_verified"] = True
        return jsonify(id=DEMO_STUDENT_ID, name=engine.catalog()["reporters"][DEMO_STUDENT_ID])

    @app.get("/api/routes")
    def routes():
        defaults = engine.catalog()
        try:
            hour = int(request.args.get("hour", defaults["default_hour"]))
        except ValueError as error:
            raise DemoError("Choose a valid hour.") from error
        return jsonify(routes=engine.routes(
            request.args.get("origin", defaults["default_origin"]),
            request.args.get("destination", defaults["default_destination"]),
            hour,
        ))

    @app.get("/api/reports")
    def reports():
        return jsonify(reports=engine.reports())

    @app.post("/api/reports")
    def add_report():
        fields = payload(("segment_id", "category"), ("note", "reporter"))
        if fields.get("reporter") == DEMO_STUDENT_ID and not session.get("demo_student_verified"):
            raise DemoError("Verify the sample school email before posting as this student.")
        report = engine.add_report(**fields)
        return jsonify(report=report), 201

    @app.get("/api/walk")
    def get_walk():
        return jsonify(walk=engine.get_walk())

    @app.post("/api/walk")
    def start_walk():
        walk = engine.start_walk(**payload(
            ("origin", "destination", "route_id"), ("mode", "contact", "hour", "share_location")
        ))
        return jsonify(walk=walk), 201

    @app.post("/api/walk/action")
    def walk_action():
        return jsonify(walk=engine.walk_action(**payload(("action",))))

    @app.post("/api/reset")
    def reset():
        payload(())
        engine.reset()
        session.clear()
        return "", 204

    return app
