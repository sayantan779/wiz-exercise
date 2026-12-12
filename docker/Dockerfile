FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /app
COPY app/requirements.txt ./requirements.txt
RUN apt-get update \
    && apt-get upgrade -y \
    && rm -rf /var/lib/apt/lists/* \
    && pip install --no-cache-dir -r requirements.txt
COPY app/ ./
ARG CANDIDATE_NAME="Candidate Name"
RUN printf '%s\n' "$CANDIDATE_NAME" > /app/wizexercise.txt \
    && useradd --create-home --uid 10001 appuser \
    && chown -R appuser:appuser /app
USER 10001
EXPOSE 8080
CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "2", "app:app"]
