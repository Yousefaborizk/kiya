FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1
WORKDIR /app

COPY whatsapp-server/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY whatsapp-server/ .

RUN useradd --system --no-create-home gateway
USER gateway

EXPOSE 8080

CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8080", "--workers", "2", "--proxy-headers", "--forwarded-allow-ips", "*"]
