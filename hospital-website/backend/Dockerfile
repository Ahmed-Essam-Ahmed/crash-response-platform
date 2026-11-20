FROM python:3.12-slim
WORKDIR /srv/hospital-website/backend
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app ./app
# SQLite lives on a volume shared read-only with the analytics service.
ENV DATABASE_URL=sqlite:////data/hospital.db
EXPOSE 8000
CMD ["python", "-m", "uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
