FROM python:3.12-slim
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    NIMMY_DB_PATH=/data/nimmy_brain.db
# Keep the package at its repository depth for config.py's root discovery.
WORKDIR /opt/nimmy/services/ai-brain
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt
RUN useradd --uid 10001 --create-home nimmy && mkdir /data && chown nimmy:nimmy /data
COPY --chown=nimmy:nimmy app ./app
USER nimmy
EXPOSE 8000
CMD ["python", "-m", "uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
