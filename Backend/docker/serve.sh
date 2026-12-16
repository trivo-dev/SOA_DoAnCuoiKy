#!/bin/sh
# Chạy web của service trong thư mục hiện tại. Biến: PORT (bắt buộc), RUN_MIGRATIONS=1 để migrate trước khi chạy.
set -e

if [ "$RUN_MIGRATIONS" = "1" ]; then
    python manage.py migrate --noinput
fi

# Một worker, nhiều luồng: auth-service giữ OTP và bộ đếm giới hạn tần suất trong bộ nhớ tiến trình (LocMemCache),
# nhiều worker thì mã OTP tạo ở worker này sẽ không tìm thấy ở worker khác
exec gunicorn config.wsgi:application --bind "0.0.0.0:${PORT}" --workers 1 --threads "${GUNICORN_THREADS:-8}" --timeout 60
