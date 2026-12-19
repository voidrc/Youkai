FROM python:3.12.16-alpine
RUN adduser -D -u 10001 app
USER 10001
WORKDIR /app
COPY app.py .
EXPOSE 8000
CMD ["python", "app.py"]
