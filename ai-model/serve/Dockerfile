# SafeDrive AI service (POST /predict). Model file is mounted, not baked in:
#   docker run -p 7001:7001 -v $PWD/models:/models ai
FROM python:3.12-slim
WORKDIR /srv
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY server.py log_page.html ./
ENV PORT=7001 MODEL_PATH=/models/random_forest_v1_final.joblib
EXPOSE 7001
# Uses the model if it is there, otherwise demo mode (rule baseline).
CMD ["sh", "-c", "if [ -f \"$MODEL_PATH\" ]; then python server.py --model \"$MODEL_PATH\" --port \"$PORT\"; else python server.py --demo --port \"$PORT\"; fi"]
