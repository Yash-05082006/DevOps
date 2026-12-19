import os

from flask import Flask, jsonify, render_template

app = Flask(__name__)
app.config["APP_TITLE"] = os.getenv("APP_TITLE", "DevOps 1 End-Term Project")


@app.get("/")
def index():
    return render_template("index.html", title=app.config["APP_TITLE"])


@app.get("/health")
def health():
    return jsonify(status="healthy"), 200
