import os
from datetime import datetime, timezone

from flask import Flask, redirect, render_template, request, url_for
from pymongo import MongoClient

app = Flask(__name__)
mongo_uri = os.environ.get("MONGODB_URI", "mongodb://localhost:27017/wizexercise")
client = MongoClient(mongo_uri, serverSelectionTimeoutMS=3000)
tasks = client.get_default_database()["tasks"]


@app.get("/health")
def health():
    try:
        client.admin.command("ping")
        return {"status": "ok", "database": "connected"}, 200
    except Exception as exc:
        app.logger.warning("Database health check failed: %s", exc)
        return {"status": "degraded", "database": "unavailable"}, 503


@app.route("/", methods=["GET", "POST"])
def index():
    if request.method == "POST":
        title = request.form.get("title", "").strip()
        if title:
            tasks.insert_one({"title": title, "created_at": datetime.now(timezone.utc)})
        return redirect(url_for("index"))
    items = list(tasks.find({}, {"title": 1}).sort("_id", -1))
    return render_template("index.html", tasks=items)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=8080)
