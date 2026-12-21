# Một image dùng chung cho mọi service: cùng requirements.txt và soa_common, chỉ khác thư mục làm việc.
# docker-compose.yml chọn service bằng working_dir và chọn tiến trình (web, relay, consumer) bằng command.
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY docker/serve.sh /usr/local/bin/serve
COPY soa_common ./soa_common
COPY services ./services

# Không chạy bằng root. Thư mục media tạo sẵn để volume gắn vào nhận đúng quyền ghi
RUN chmod +x /usr/local/bin/serve \
    && useradd --create-home app \
    && mkdir -p services/receipt_service/media \
    && chown app services/receipt_service/media services/registry_service
USER app

CMD ["serve"]
