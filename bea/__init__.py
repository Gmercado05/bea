"""Bea's Flask application and JSON interface."""

from pathlib import Path
from time import time

from flask import Flask, jsonify, render_template, request
from werkzeug.exceptions import BadRequest, RequestEntityTooLarge

from .data import Repository
from .engine import DemoError, Engine


def create_app(config=None):
    app = Flask(__name__, instance_relative_config=True)
    app.config.from_mapping(
        DATABASE=Path(app.instance_path) / "bea.sqlite3",
        CLOCK=time,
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
        return jsonify(engine.catalog())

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
        report = engine.add_report(**payload(
            ("segment_id", "category"), ("note", "reporter")
        ))
        return jsonify(report=report), 201

    @app.get("/api/walk")
    def get_walk():
        return jsonify(walk=engine.get_walk())

    @app.post("/api/walk")
    def start_walk():
        walk = engine.start_walk(**payload(
            ("origin", "destination", "route_id"), ("mode", "contact", "hour")
        ))
        return jsonify(walk=walk), 201

    @app.post("/api/walk/action")
    def walk_action():
        return jsonify(walk=engine.walk_action(**payload(("action",))))

    @app.post("/api/reset")
    def reset():
        payload(())
        engine.reset()
        return "", 204

    return app
