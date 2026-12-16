#!/bin/bash
# Tạo một database cho mỗi service (Autonomy). PostgreSQL chỉ chạy file này khi volume dữ liệu còn trống.
set -e

for database in $SERVICE_DATABASES; do
    psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres -c "CREATE DATABASE \"$database\""
done
