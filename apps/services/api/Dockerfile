FROM python:3.12-slim-trixie
RUN apt-get update && apt-get install -y --no-install-recommends libgdal36 ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /app/services/api
COPY apps/services/api/requirements.txt .
RUN --mount=type=secret,id=ca,target=/etc/ssl/certs/ca-certificates.crt pip install --no-cache-dir -r requirements.txt
COPY --chown=10001:10001 apps/services/api .
ENV SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
ENV DJANGO_SETTINGS_MODULE=core.settings
CMD ["uvicorn","core.asgi:application","--host","0.0.0.0","--port","3000","--no-access-log"]
