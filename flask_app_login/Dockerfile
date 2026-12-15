# Docker-image voor flask_app_login (signup, login, dashboard)
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    DEPLOY_MODE=docker \
    LOGIN_DB=/data/login.db

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

# De SQLite-database staat in /data: daar koppelt het deploymentscript een
# Docker-volume aan, zodat accounts een nieuwe container overleven.
RUN mkdir -p /data
VOLUME ["/data"]

EXPOSE 5555

CMD ["python", "app.py"]
