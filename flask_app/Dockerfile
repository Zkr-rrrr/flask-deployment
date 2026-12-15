# Docker-image voor flask_app (datum, tijd en weer in Brussel)
FROM python:3.12-slim

# Geen .pyc-bestanden en ongebufferde uitvoer (logs direct zichtbaar in docker logs)
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    DEPLOY_MODE=docker

WORKDIR /app

# Eerst alleen requirements.txt kopiëren: deze laag blijft in de cache
# zolang de dependencies niet wijzigen, waardoor een rebuild sneller gaat.
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Daarna de broncode en templates
COPY . .

EXPOSE 5050

CMD ["python", "app.py"]
