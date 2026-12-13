FROM python:3.11-slim
WORKDIR /app
COPY services/ai/gemini_nlp/requirements-hosted.txt /app/requirements.txt
RUN python -m pip install --no-cache-dir -r /app/requirements.txt
COPY services/ai/gemini_nlp /app/services/ai/gemini_nlp
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 PORT=8080
EXPOSE 8080
CMD ["sh", "-c", "exec uvicorn services.ai.gemini_nlp.hosted_api:app --host 0.0.0.0 --port ${PORT}"]
