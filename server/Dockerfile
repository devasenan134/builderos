FROM python:3.12-slim
WORKDIR /srv
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app ./app
ENV BUILDEROS_ROOT=/data BUILDEROS_DOWNLOADS=/downloads PYTHONUNBUFFERED=1
USER 1000:1000
EXPOSE 8160
HEALTHCHECK --interval=60s --timeout=5s CMD python -c "import urllib.request;urllib.request.urlopen('http://127.0.0.1:8160/api/health')"
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8160", "--proxy-headers"]
