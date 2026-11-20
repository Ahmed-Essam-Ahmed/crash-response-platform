FROM python:3.12-slim
WORKDIR /srv/data-analytics/service
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY *.py ./
ENV DB_PATH=/data/hospital.db
EXPOSE 8001
CMD ["python", "-m", "uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8001"]
