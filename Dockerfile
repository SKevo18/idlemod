# The idlemod webserver with the CLI it runs to pack mods. The original game files (data/, not in git) are mounted at
# /app/data; packed files land in /app/webserver/cache, which the front proxy serves at /cache/.
FROM golang:1.23-alpine AS cli
WORKDIR /src/cli
COPY cli/go.mod cli/go.sum ./
RUN go mod download
COPY cli/ ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o /out/idlemod .

FROM python:3.12-slim
WORKDIR /app
COPY webserver/requirements.txt webserver/requirements.txt
RUN pip install --no-cache-dir -r webserver/requirements.txt
COPY mods/ mods/
COPY webserver/ webserver/
COPY --from=cli /out/idlemod build/idlemod
# www-data, so the host's nginx (also www-data) can read the cache it serves
USER 33:33
WORKDIR /app/webserver
ENV PYTHONPATH=/app/webserver PYTHONUNBUFFERED=1
EXPOSE 8080
CMD ["hypercorn", "app:WEBSERVER", "--bind=0.0.0.0:8080", "-k", "uvloop", "-w", "2"]
