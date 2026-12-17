# Scan/OCR service

`scan-service` accepts a receipt ID, verifies ownership through `receipt-service`, and queues OCR. `scan-worker` reads the verified file from the read-only `receipt-media` volume, runs Vietnamese PaddleOCR, parses total/date/merchant, suggests a category, and publishes `scan.completed` or `scan.failed` through the outbox.

## API

- `POST /api/scans/` with `{"receipt_id": 123}` returns `202` and a queued job.
- `GET /api/scans/{id}/` returns job status and parsed fields. Jobs are scoped to the signed-in user.
- `POST /api/scans/{id}/feedback/` accepts corrected `merchant`, `total_amount`, `spent_at` (`YYYY-MM-DD`), and `category_slug`. Merchant/category corrections become per-user suggestions for later scans.

## Local Docker

From the repository root, rebuild/start only the Scan containers with:

```powershell
docker compose up -d --build scan-service scan-relay scan-worker
```

The first OCR request downloads Vietnamese OCR models into the persistent `scan-models` volume. The worker limits OCR processing to 60 seconds per receipt.

## Accuracy measurement

Receipt images can contain names, addresses, payment details, and tax identifiers. Keep the 20-image evaluation set outside Git and use receipts approved for this purpose. Create a CSV with `image_path,expected_total`, where `image_path` is relative to the CSV or absolute and `expected_total` is the integer VND amount. Then run inside the worker image:

```powershell
docker compose run --rm -v "${PWD}/private_receipts:/dataset:ro" scan-worker python manage.py evaluate_scan_accuracy --csv /dataset/ground_truth.csv
```

The command requires 20 labeled images by default and reports exact-match accuracy for the extracted total.
