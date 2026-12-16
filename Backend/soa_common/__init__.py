"""Thư viện dùng chung cho mọi service của ExpenseSnap (nguyên tắc Reusability).

Gồm: cấu hình Django nền, client gọi Service Registry, endpoint /health/, cơ chế heartbeat,
X-Request-Id (request_id.py) và giao tiếp bất đồng bộ qua RabbitMQ (gói messaging: outbox và consumer).
"""
